import NTUTCore
import SwiftUI

public struct CourseMaterialsView: View {
    @EnvironmentObject private var appState: AppState
    public let course: Course
    public let downloadManager: DownloadManager

    @State private var searchText: String = ""
    @State private var filterKind: FilterOption = .all
    @State private var localExistingByMaterialId: [String: URL] = [:]

    private enum FilterOption: String, CaseIterable {
        case all = "全部"
        case documents = "教材檔案"
        case videos = "上課錄影"
    }

    public init(course: Course, downloadManager: DownloadManager) {
        self.course = course
        self.downloadManager = downloadManager
    }

    private var allMaterials: [CourseMaterial] {
        appState.materialsByCourseId[course.id] ?? []
    }

    private var filteredMaterials: [CourseMaterial] {
        allMaterials.filter { item in
            let matchesSearch = searchText.isEmpty
                || item.title.localizedCaseInsensitiveContains(searchText)
                || item.folderPath.localizedCaseInsensitiveContains(searchText)

            let matchesFilter: Bool
            switch filterKind {
            case .all:
                matchesFilter = true
            case .documents:
                matchesFilter = item.kind != .video
            case .videos:
                matchesFilter = item.kind == .video
            }

            return matchesSearch && matchesFilter
        }
    }

    private var selectedIds: Set<String> {
        appState.selectedMaterialIdsByCourse[course.id] ?? []
    }

    private var isLoading: Bool {
        appState.loadingCourseIds.contains(course.id)
    }

    private var errorMessage: String? {
        appState.materialErrorByCourseId[course.id]
    }

    public var body: some View {
        VStack(spacing: 0) {
            courseHeader
            Divider()
            actionToolbar
            Divider()
            contentArea
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: course.id) {
            await appState.loadMaterials(for: course)
            await scanLocalFilesAsync()
        }
    }

    private func scanLocalFilesAsync() async {
        guard let folderURL = appState.courseFolderURL(for: course) else {
            localExistingByMaterialId = [:]
            return
        }
        let materialsSnapshot = allMaterials
        let scanned: [String: URL] = await Task.detached(priority: .utility) {
            var map: [String: URL] = [:]
            for mat in materialsSnapshot {
                if let url = FilePathHelper.existingDownloadedFile(
                    in: folderURL,
                    materialTitle: mat.title,
                    kind: mat.kind
                ) {
                    map[mat.id] = url
                }
            }
            return map
        }.value
        localExistingByMaterialId = scanned
    }

    private var courseHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(course.name)
                        .font(.system(size: 18, weight: .semibold))
                        .lineLimit(1)
                    Text(course.id)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                HStack(spacing: 12) {
                    if !course.teacherSummary.isEmpty {
                        Label(course.teacherSummary, systemImage: "person")
                    }
                    if !course.classroomSummary.isEmpty {
                        Label(course.classroomSummary, systemImage: "mappin.and.ellipse")
                    }
                    if !allMaterials.isEmpty {
                        Label("共 \(allMaterials.count) 項教材", systemImage: "doc.on.doc")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            Spacer()

            if let folderURL = appState.courseFolderURL(for: course) {
                Button {
                    appState.revealInFinder(folderURL)
                } label: {
                    Label("開啟資料夾", systemImage: "folder")
                }
                .buttonStyle(.bordered)
            }

            Button {
                Task {
                    await appState.loadMaterials(for: course, forceRefresh: true)
                    await scanLocalFilesAsync()
                }
            } label: {
                Label("重新讀取", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
            .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var actionToolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜尋教材名稱或目錄...", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 180)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Picker("篩選", selection: $filterKind) {
                ForEach(FilterOption.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)

            Button("全選") {
                appState.setSelection(materialIds: filteredMaterials.map(\.id), courseId: course.id)
            }
            .buttonStyle(.bordered)
            .disabled(filteredMaterials.isEmpty)
            .keyboardShortcut("a", modifiers: .command)

            Button("取消全選") {
                appState.clearSelection(courseId: course.id)
            }
            .buttonStyle(.bordered)
            .disabled(selectedIds.isEmpty)

            Spacer()

            Menu {
                Button {
                    appState.preferredVideoChannel = "2"
                } label: {
                    HStack {
                        Text("Channel 2（預設：投影片／主畫面）")
                        if appState.preferredVideoChannel == "2" {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                Button {
                    appState.preferredVideoChannel = "1"
                } label: {
                    HStack {
                        Text("Channel 1（教室鏡頭）")
                        if appState.preferredVideoChannel == "1" {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Label("影片軌道：ch=\(appState.preferredVideoChannel)", systemImage: "film")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderedButton)
            .fixedSize()

            Button {
                appState.downloadSelected(for: course)
            } label: {
                Label("下載已勾選 (\(selectedIds.count))", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
            .disabled(selectedIds.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.5))
    }

    @ViewBuilder
    private var contentArea: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在從 i-Plus 載入「\(course.name)」教材目錄...")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28))
                    .foregroundStyle(AppTheme.error)
                Text(errorMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                Button("重試") {
                    Task {
                        await appState.loadMaterials(for: course, forceRefresh: true)
                        await scanLocalFilesAsync()
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredMaterials.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text(allMaterials.isEmpty ? "這門課程目前沒有上傳任何 i-Plus 教材" : "找不到符合篩選條件的教材")
                    .font(.system(size: 13.5, weight: .medium))
                if !allMaterials.isEmpty {
                    Button("清除篩選條件") {
                        searchText = ""
                        filterKind = .all
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(filteredMaterials) { material in
                    materialRow(material)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private func materialRow(_ material: CourseMaterial) -> some View {
        let isChecked = selectedIds.contains(material.id)
        let cachedLocal = localExistingByMaterialId[material.id]

        return HStack(spacing: 12) {
            Button {
                appState.toggleSelection(materialId: material.id, courseId: course.id)
            } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(isChecked ? AppTheme.accent : .secondary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)

            Image(systemName: iconName(for: material.kind))
                .font(.system(size: 14))
                .foregroundStyle(badgeColor(for: material.kind))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(material.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                if !material.folderPath.isEmpty {
                    Text(material.folderPath)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Isolated subview with fixed width so download ticks never shift sibling views
            MaterialRowStatusView(
                downloadManager: downloadManager,
                material: material,
                course: course,
                semester: appState.selectedSemester,
                cachedLocalURL: cachedLocal,
                onReveal: { url in appState.revealInFinder(url) }
            )
            .frame(width: 175, alignment: .trailing)

            Text(material.kind.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(badgeColor(for: material.kind))
                .frame(width: 58, height: 20)
                .background(badgeColor(for: material.kind).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(minHeight: 34)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            appState.toggleSelection(materialId: material.id, courseId: course.id)
        }
    }

    private func iconName(for kind: MaterialKind) -> String {
        switch kind {
        case .video: return "film.fill"
        case .pdf: return "doc.richtext.fill"
        case .file: return "doc.fill"
        case .externalLink: return "link"
        case .unknown: return "doc.text"
        }
    }

    private func badgeColor(for kind: MaterialKind) -> Color {
        switch kind {
        case .video: return AppTheme.videoBadge
        case .pdf: return AppTheme.accent
        case .file: return .secondary
        case .externalLink: return AppTheme.skipped
        case .unknown: return .secondary
        }
    }
}

/// Isolated observer for per-row download progress so live download updates
/// never trigger full-list re-renders or horizontal layout jitter.
private struct MaterialRowStatusView: View {
    @ObservedObject var downloadManager: DownloadManager
    let material: CourseMaterial
    let course: Course
    let semester: Semester?
    let cachedLocalURL: URL?
    let onReveal: (URL) -> Void

    var body: some View {
        let taskStatus = semester.flatMap {
            downloadManager.status(for: material, course: course, semester: $0)
        }

        Group {
            if let taskStatus {
                statusContent(taskStatus)
            } else if let cachedLocalURL {
                Button {
                    onReveal(cachedLocalURL)
                } label: {
                    Label("已下載", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.success)
                }
                .buttonStyle(.plain)
                .help("在 Finder 中顯示：\(cachedLocalURL.lastPathComponent)")
            } else {
                Color.clear
            }
        }
        .transaction { $0.animation = nil }
    }

    @ViewBuilder
    private func statusContent(_ status: DownloadTaskStatus) -> some View {
        switch status {
        case .queued:
            Text("排隊中")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        case .resolving:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("解析連結...")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        case .downloading(let received, let total):
            HStack(spacing: 8) {
                if total > 0 {
                    ProgressView(value: Double(received), total: Double(total))
                        .frame(width: 96)
                    Text("\(Int(Double(received) * 100 / Double(total)))%")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                } else {
                    ProgressView().controlSize(.mini)
                    Text(AppTheme.formatBytes(received))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 72, alignment: .trailing)
                }
            }
        case .skipped(let url):
            Button {
                onReveal(url)
            } label: {
                Label("已存在（跳過）", systemImage: "arrow.uturn.right.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.skipped)
            }
            .buttonStyle(.plain)
        case .completed(let url):
            Button {
                onReveal(url)
            } label: {
                Label("下載完成", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.success)
            }
            .buttonStyle(.plain)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.error)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(msg)
        case .cancelled:
            Text("已取消")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }
}
