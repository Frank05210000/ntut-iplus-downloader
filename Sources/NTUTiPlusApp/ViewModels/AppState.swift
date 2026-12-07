import AppKit
import Foundation
import NTUTCore
import SwiftUI

public enum SidebarDestination: Hashable {
    case timetable
    case course(Course)
}

@MainActor
public final class AppState: ObservableObject {
    public let httpClient: NTUTHTTPClient
    public let authService: NTUTAuthService
    public let courseService: CourseService
    public let iPlusService: IPlusService
    public let downloadManager: DownloadManager

    // Auth state
    @Published public var isAuthenticated: Bool = false
    @Published public var isRestoringSession: Bool = true
    @Published public var isLoggingIn: Bool = false
    @Published public var userProfile: UserProfile?
    @Published public var loginError: String?

    // Semester & Course state
    @Published public var semesters: [Semester] = []
    @Published public var selectedSemester: Semester?
    @Published public var courses: [Course] = []
    @Published public var isLoadingCourses: Bool = false
    @Published public var courseError: String?
    @Published public var sidebarSelection: SidebarDestination? = .timetable

    // Materials state (cached per course ID)
    @Published public var materialsByCourseId: [String: [CourseMaterial]] = [:]
    @Published public var loadingCourseIds: Set<String> = []
    @Published public var materialErrorByCourseId: [String: String] = [:]
    @Published public var selectedMaterialIdsByCourse: [String: Set<String>] = [:]

    // Settings
    @Published public var downloadRootDirectory: URL {
        didSet {
            UserDefaults.standard.set(downloadRootDirectory.path, forKey: Self.downloadDirKey)
        }
    }

    @Published public var preferredVideoChannel: String {
        didSet {
            UserDefaults.standard.set(preferredVideoChannel, forKey: Self.videoChannelKey)
            downloadManager.preferredVideoChannel = preferredVideoChannel
        }
    }

    private static let downloadDirKey = "ntut_download_root_dir"
    private static let videoChannelKey = "ntut_preferred_video_channel"

    public init() {
        let defaultDir: URL
        if let savedPath = UserDefaults.standard.string(forKey: Self.downloadDirKey), !savedPath.isEmpty {
            defaultDir = URL(fileURLWithPath: savedPath, isDirectory: true)
        } else {
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
            defaultDir = downloads.appendingPathComponent("NTUT-iPlus", isDirectory: true)
        }
        let savedChannel = UserDefaults.standard.string(forKey: Self.videoChannelKey) ?? "2"

        self.downloadRootDirectory = defaultDir
        self.preferredVideoChannel = savedChannel

        let client = NTUTHTTPClient()
        let auth = NTUTAuthService(httpClient: client)
        let course = CourseService(httpClient: client, authService: auth)
        let iPlus = IPlusService(httpClient: client, authService: auth)

        self.httpClient = client
        self.authService = auth
        self.courseService = course
        self.iPlusService = iPlus

        var rootDirBox = defaultDir
        let dm = DownloadManager(
            httpClient: client,
            iPlusService: iPlus,
            rootDirectoryProvider: {
                if let saved = UserDefaults.standard.string(forKey: AppState.downloadDirKey), !saved.isEmpty {
                    return URL(fileURLWithPath: saved, isDirectory: true)
                }
                return rootDirBox
            }
        )
        dm.preferredVideoChannel = savedChannel
        self.downloadManager = dm
        rootDirBox = defaultDir
    }

    public func bootstrap() async {
        isRestoringSession = true
        defer { isRestoringSession = false }

        do {
            if let profile = try await authService.tryAutoLogin() {
                userProfile = profile
                isAuthenticated = true
                await loadSemestersAndCourses()
            }
        } catch {
            // Fall back to login screen silently if stored credentials failed
            loginError = error.localizedDescription
            isAuthenticated = false
        }
    }

    public func login(account: String, password: String, remember: Bool) async {
        isLoggingIn = true
        loginError = nil
        defer { isLoggingIn = false }

        do {
            let profile = try await authService.login(
                account: account,
                password: password,
                rememberInKeychain: remember
            )
            userProfile = profile
            isAuthenticated = true
            await loadSemestersAndCourses()
        } catch {
            loginError = error.localizedDescription
        }
    }

    public func logout() async {
        await authService.logout()
        await courseService.resetSession()
        await iPlusService.resetSession()
        isAuthenticated = false
        userProfile = nil
        semesters = []
        selectedSemester = nil
        courses = []
        materialsByCourseId = [:]
        selectedMaterialIdsByCourse = [:]
        sidebarSelection = .timetable
        loginError = nil
    }

    public func clearCookiesOnly() async {
        httpClient.clearCookies()
        await courseService.resetSession()
        await iPlusService.resetSession()
    }

    public func loadSemestersAndCourses() async {
        guard let studentId = userProfile?.account else { return }
        isLoadingCourses = true
        courseError = nil
        defer { isLoadingCourses = false }

        do {
            let fetchedSemesters = try await courseService.fetchSemesters(studentId: studentId)
            semesters = fetchedSemesters
            if selectedSemester == nil || !fetchedSemesters.contains(where: { $0.id == selectedSemester?.id }) {
                selectedSemester = fetchedSemesters.first
            }
            if let semester = selectedSemester {
                await loadCourses(for: semester)
            }
        } catch {
            courseError = error.localizedDescription
        }
    }

    public func selectSemester(_ semester: Semester) async {
        selectedSemester = semester
        sidebarSelection = .timetable
        await loadCourses(for: semester)
    }

    public func loadCourses(for semester: Semester) async {
        guard let studentId = userProfile?.account else { return }
        isLoadingCourses = true
        courseError = nil
        defer { isLoadingCourses = false }

        do {
            let fetched = try await courseService.fetchCourses(studentId: studentId, semester: semester)
            courses = fetched
        } catch {
            courseError = error.localizedDescription
        }
    }

    public func loadMaterials(for course: Course, forceRefresh: Bool = false) async {
        if !forceRefresh, materialsByCourseId[course.id] != nil {
            return
        }
        loadingCourseIds.insert(course.id)
        materialErrorByCourseId[course.id] = nil
        defer { loadingCourseIds.remove(course.id) }

        do {
            let items = try await iPlusService.fetchMaterials(courseId: course.id)
            materialsByCourseId[course.id] = items
        } catch {
            materialErrorByCourseId[course.id] = error.localizedDescription
        }
    }

    public func toggleSelection(materialId: String, courseId: String) {
        var set = selectedMaterialIdsByCourse[courseId] ?? []
        if set.contains(materialId) {
            set.remove(materialId)
        } else {
            set.insert(materialId)
        }
        selectedMaterialIdsByCourse[courseId] = set
    }

    public func setSelection(materialIds: [String], courseId: String) {
        selectedMaterialIdsByCourse[courseId] = Set(materialIds)
    }

    public func clearSelection(courseId: String) {
        selectedMaterialIdsByCourse[courseId] = []
    }

    public func downloadSelected(for course: Course) {
        guard let semester = selectedSemester,
              let materials = materialsByCourseId[course.id],
              let selectedIds = selectedMaterialIdsByCourse[course.id],
              !selectedIds.isEmpty else {
            return
        }
        let chosen = materials.filter { selectedIds.contains($0.id) }
        downloadManager.enqueue(materials: chosen, course: course, semester: semester)
    }

    public func chooseDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇下載資料夾"
        panel.directoryURL = downloadRootDirectory

        if panel.runModal() == .OK, let url = panel.url {
            downloadRootDirectory = url
        }
    }

    public func revealInFinder(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            NSWorkspace.shared.open(url)
        }
    }

    public func courseFolderURL(for course: Course) -> URL? {
        guard let semester = selectedSemester else { return nil }
        return FilePathHelper.courseDirectory(
            rootDirectory: downloadRootDirectory,
            semester: semester,
            courseName: course.name
        )
    }
}
