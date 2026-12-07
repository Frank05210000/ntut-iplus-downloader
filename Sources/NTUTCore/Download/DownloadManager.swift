import Foundation

public enum DownloadTaskStatus: Equatable, Sendable {
    case queued
    case resolving
    case downloading(receivedBytes: Int64, totalBytes: Int64)
    case skipped(localPath: URL)
    case completed(localPath: URL)
    case failed(message: String)
    case cancelled

    public var isTerminal: Bool {
        switch self {
        case .skipped, .completed, .failed, .cancelled:
            return true
        case .queued, .resolving, .downloading:
            return false
        }
    }

    public var progress: Double? {
        if case .downloading(let received, let total) = self, total > 0 {
            return min(1.0, max(0.0, Double(received) / Double(total)))
        }
        if case .completed = self { return 1.0 }
        if case .skipped = self { return 1.0 }
        return nil
    }
}

public struct DownloadTaskItem: Identifiable, Sendable {
    public let id: String
    public let material: CourseMaterial
    public let course: Course
    public let semester: Semester
    public var status: DownloadTaskStatus
    public var resolvedKind: MaterialKind
    public var localFileURL: URL?

    public init(
        material: CourseMaterial,
        course: Course,
        semester: Semester,
        status: DownloadTaskStatus = .queued
    ) {
        self.id = "\(semester.id)_\(course.id)_\(material.id)"
        self.material = material
        self.course = course
        self.semester = semester
        self.status = status
        self.resolvedKind = material.kind
    }
}

public enum FilePathHelper {
    public static func sanitizeFileName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|\n\r\t")
        let cleaned = raw
            .components(separatedBy: forbidden)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "untitled" : cleaned
    }

    public static func courseDirectory(
        rootDirectory: URL,
        semester: Semester,
        courseName: String
    ) -> URL {
        rootDirectory
            .appendingPathComponent(sanitizeFileName(semester.folderName), isDirectory: true)
            .appendingPathComponent(sanitizeFileName(courseName), isDirectory: true)
    }

    public static func resolveFileName(
        title: String,
        kind: MaterialKind,
        contentDisposition: String? = nil,
        contentType: String? = nil,
        url: URL? = nil
    ) -> String {
        let baseName = sanitizeFileName(title)
        if kind == .video {
            return baseName.lowercased().hasSuffix(".mp4") ? baseName : "\(baseName).mp4"
        }

        // Extract extension from Content-Disposition if available
        if let cd = contentDisposition,
           let ext = extractExtension(fromContentDisposition: cd), !ext.isEmpty {
            return appendExtensionIfNeeded(baseName: baseName, ext: ext)
        }

        // Extract extension from URL path
        if let urlExt = url?.pathExtension, !urlExt.isEmpty, urlExt.lowercased() != "php" {
            return appendExtensionIfNeeded(baseName: baseName, ext: urlExt)
        }

        // Fallback to Content-Type
        if let ct = contentType?.lowercased() {
            if ct.contains("pdf") {
                return appendExtensionIfNeeded(baseName: baseName, ext: "pdf")
            }
            if ct.contains("mp4") || ct.contains("video/") {
                return appendExtensionIfNeeded(baseName: baseName, ext: "mp4")
            }
            if ct.contains("zip") {
                return appendExtensionIfNeeded(baseName: baseName, ext: "zip")
            }
        }

        if kind == .pdf {
            return appendExtensionIfNeeded(baseName: baseName, ext: "pdf")
        }

        return baseName
    }

    public static func existingDownloadedFile(
        in directory: URL,
        materialTitle: String,
        kind: MaterialKind
    ) -> URL? {
        let expectedBase = sanitizeFileName(materialTitle)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        for fileURL in contents {
            if fileURL.pathExtension == "part" { continue }
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0 else { continue }

            let fileName = fileURL.lastPathComponent
            let stem = fileURL.deletingPathExtension().lastPathComponent
            if fileName == expectedBase || stem == expectedBase {
                if kind == .video && fileURL.pathExtension.lowercased() != "mp4" {
                    continue
                }
                return fileURL
            }
        }
        return nil
    }

    private static func appendExtensionIfNeeded(baseName: String, ext: String) -> String {
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        guard !cleanExt.isEmpty else { return baseName }
        if baseName.lowercased().hasSuffix(".\(cleanExt)") {
            return baseName
        }
        return "\(baseName).\(cleanExt)"
    }

    private static func extractExtension(fromContentDisposition cd: String) -> String? {
        let patterns = [
            #"filename\*=UTF-8''([^;\s]+)"#,
            #"filename=["']?([^"';]+)["']?"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(cd.startIndex..<cd.endIndex, in: cd)
                if let match = regex.firstMatch(in: cd, range: range),
                   let groupRange = Range(match.range(at: 1), in: cd) {
                    let rawName = String(cd[groupRange]).removingPercentEncoding ?? String(cd[groupRange])
                    let ext = URL(fileURLWithPath: rawName).pathExtension
                    if !ext.isEmpty {
                        return ext
                    }
                }
            }
        }
        return nil
    }
}

/// Manages concurrent downloads for normal course files (max 3) and strictly serial downloads
/// for `istream.ntut.edu.tw` lecture videos so server-side PHP video sessions never collide.
@MainActor
public final class DownloadManager: ObservableObject {
    @Published public private(set) var tasks: [DownloadTaskItem] = []
    @Published public var preferredVideoChannel: String = "2"

    private let httpClient: NTUTHTTPClient
    private let iPlusService: IPlusService
    private var rootDirectoryProvider: () -> URL

    private var activeHandles: [String: Task<Void, Never>] = [:]
    private var videoQueueTask: Task<Void, Never>?
    private var pendingVideoIds: [String] = []
    private var pendingFileIds: [String] = []
    private var activeFileCount: Int = 0
    private let maxConcurrentFiles = 3

    public init(
        httpClient: NTUTHTTPClient,
        iPlusService: IPlusService,
        rootDirectoryProvider: @escaping () -> URL
    ) {
        self.httpClient = httpClient
        self.iPlusService = iPlusService
        self.rootDirectoryProvider = rootDirectoryProvider
    }

    public var activeCount: Int {
        tasks.filter { !$0.status.isTerminal }.count
    }

    public func enqueue(
        materials: [CourseMaterial],
        course: Course,
        semester: Semester
    ) {
        let courseDir = FilePathHelper.courseDirectory(
            rootDirectory: rootDirectoryProvider(),
            semester: semester,
            courseName: course.name
        )

        for material in materials {
            let taskItem = DownloadTaskItem(material: material, course: course, semester: semester)

            if let existingIdx = tasks.firstIndex(where: { $0.id == taskItem.id }) {
                if !tasks[existingIdx].status.isTerminal {
                    continue
                }
                tasks.remove(at: existingIdx)
            }

            // Fast-path: check if already downloaded on disk
            if let existing = FilePathHelper.existingDownloadedFile(
                in: courseDir,
                materialTitle: material.title,
                kind: material.kind
            ) {
                var skipped = taskItem
                skipped.status = .skipped(localPath: existing)
                skipped.localFileURL = existing
                tasks.insert(skipped, at: 0)
                continue
            }

            tasks.insert(taskItem, at: 0)
            if material.kind == .video {
                pendingVideoIds.append(taskItem.id)
            } else {
                pendingFileIds.append(taskItem.id)
            }
        }

        pumpFileQueue()
        pumpVideoQueue()
    }

    public func cancelTask(id: String) {
        pendingFileIds.removeAll { $0 == id }
        pendingVideoIds.removeAll { $0 == id }
        activeHandles[id]?.cancel()
        activeHandles[id] = nil
        updateStatus(id: id, status: .cancelled)
    }

    public func retryTask(id: String) {
        guard let item = tasks.first(where: { $0.id == id }) else { return }
        enqueue(materials: [item.material], course: item.course, semester: item.semester)
    }

    public func clearFinished() {
        tasks.removeAll { $0.status.isTerminal }
    }

    public func status(for material: CourseMaterial, course: Course, semester: Semester) -> DownloadTaskStatus? {
        let id = "\(semester.id)_\(course.id)_\(material.id)"
        return tasks.first(where: { $0.id == id })?.status
    }

    private func pumpFileQueue() {
        while activeFileCount < maxConcurrentFiles, !pendingFileIds.isEmpty {
            let nextId = pendingFileIds.removeFirst()
            guard let item = tasks.first(where: { $0.id == nextId }),
                  !item.status.isTerminal else {
                continue
            }
            activeFileCount += 1
            let handle = Task { [weak self] in
                guard let self else { return }
                await self.executeItem(id: nextId, allowVideoDefer: true)
                self.activeFileCount -= 1
                self.activeHandles[nextId] = nil
                self.pumpFileQueue()
            }
            activeHandles[nextId] = handle
        }
    }

    private func pumpVideoQueue() {
        guard videoQueueTask == nil else { return }
        videoQueueTask = Task { [weak self] in
            guard let self else { return }
            while !self.pendingVideoIds.isEmpty {
                let nextId = self.pendingVideoIds.removeFirst()
                guard let item = self.tasks.first(where: { $0.id == nextId }),
                      !item.status.isTerminal else {
                    continue
                }
                await self.executeItem(id: nextId, allowVideoDefer: false)
            }
            self.videoQueueTask = nil
        }
    }

    private func executeItem(id: String, allowVideoDefer: Bool) async {
        guard let item = tasks.first(where: { $0.id == id }) else { return }
        updateStatus(id: id, status: .resolving)

        do {
            try Task.checkCancellation()
            let resolved = try await iPlusService.resolveMaterial(item.material, courseId: item.course.id)
            updateKind(id: id, kind: resolved.kind)

            // If a previously `.unknown` item turned out to be an istream video while running on the
            // parallel file queue, defer it to the strictly serial video queue to protect PHP session!
            if allowVideoDefer && resolved.kind == .video {
                updateStatus(id: id, status: .queued)
                pendingVideoIds.append(id)
                pumpVideoQueue()
                return
            }

            if resolved.kind == .externalLink {
                updateStatus(id: id, status: .failed(message: "此項目為外部網站連結（\(resolved.url)），請於瀏覽器開啟"))
                return
            }

            let courseDir = FilePathHelper.courseDirectory(
                rootDirectory: rootDirectoryProvider(),
                semester: item.semester,
                courseName: item.course.name
            )

            // Re-check disk existence once kind is definitively known
            if let existing = FilePathHelper.existingDownloadedFile(
                in: courseDir,
                materialTitle: item.material.title,
                kind: resolved.kind
            ) {
                updateCompleted(id: id, url: existing, skipped: true)
                return
            }

            let downloadURLString: String
            let referer: String
            if resolved.kind == .video {
                let prepared = try await iPlusService.prepareVideoStream(
                    videoPageURL: resolved.url,
                    preferredChannel: preferredVideoChannel
                )
                downloadURLString = prepared.streamURL.absoluteString
                referer = prepared.referer
            } else {
                downloadURLString = resolved.url
                referer = resolved.referer
            }

            let initialName = FilePathHelper.resolveFileName(
                title: item.material.title,
                kind: resolved.kind,
                url: URL(string: downloadURLString)
            )
            let tempTarget = courseDir.appendingPathComponent(initialName)

            updateStatus(id: id, status: .downloading(receivedBytes: 0, totalBytes: -1))

            let (_, responseHeaders) = try await httpClient.downloadToFile(
                urlString: downloadURLString,
                destinationURL: tempTarget,
                referer: referer,
                onProgress: { [weak self] received, total in
                    Task { @MainActor [weak self] in
                        self?.updateStatus(
                            id: id,
                            status: .downloading(receivedBytes: received, totalBytes: total)
                        )
                    }
                }
            )

            // Refine filename extension from response headers if initialName lacked one
            let finalName = FilePathHelper.resolveFileName(
                title: item.material.title,
                kind: resolved.kind,
                contentDisposition: responseHeaders.first { $0.key.lowercased() == "content-disposition" }?.value,
                contentType: responseHeaders.first { $0.key.lowercased() == "content-type" }?.value,
                url: URL(string: downloadURLString)
            )
            let finalURL = courseDir.appendingPathComponent(finalName)
            if finalURL != tempTarget {
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try? FileManager.default.removeItem(at: finalURL)
                }
                try? FileManager.default.moveItem(at: tempTarget, to: finalURL)
            }

            updateCompleted(id: id, url: finalURL, skipped: false)
        } catch is CancellationError {
            updateStatus(id: id, status: .cancelled)
        } catch {
            updateStatus(id: id, status: .failed(message: error.localizedDescription))
        }
    }

    private func updateStatus(id: String, status: DownloadTaskStatus) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].status = status
    }

    private func updateKind(id: String, kind: MaterialKind) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].resolvedKind = kind
    }

    private func updateCompleted(id: String, url: URL, skipped: Bool) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].localFileURL = url
        tasks[idx].status = skipped ? .skipped(localPath: url) : .completed(localPath: url)
    }
}
