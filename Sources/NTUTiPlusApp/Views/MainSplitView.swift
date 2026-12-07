import NTUTCore
import SwiftUI

public struct MainSplitView: View {
    @EnvironmentObject private var appState: AppState

    public init() {}

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 240, ideal: 268, max: 320)
        } detail: {
            VStack(spacing: 0) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                DownloadQueueBar(downloadManager: appState.downloadManager)
            }
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Semester Picker Header
            VStack(alignment: .leading, spacing: 6) {
                Text("學期")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Picker("選擇學期", selection: Binding<Semester?>(
                        get: { appState.selectedSemester },
                        set: { newValue in
                            if let sem = newValue {
                                Task { await appState.selectSemester(sem) }
                            }
                        }
                    )) {
                        if appState.semesters.isEmpty {
                            Text("載入學期中...").tag(Semester?.none)
                        } else {
                            ForEach(appState.semesters) { sem in
                                Text(sem.displayName).tag(Semester?.some(sem))
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)

                    Button {
                        Task { await appState.loadSemestersAndCourses() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("重新整理學期與課表")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            // Navigation List: Timetable + Course Names
            List(selection: $appState.sidebarSelection) {
                Section("總覽") {
                    Label("本學期課表", systemImage: "calendar")
                        .font(.system(size: 13, weight: .medium))
                        .tag(SidebarDestination.timetable)
                }

                Section("本學期課程（\(appState.courses.count)）") {
                    if appState.courses.isEmpty && !appState.isLoadingCourses {
                        Text("尚無課程")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.courses) { course in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(AppTheme.courseTint(for: course.id))
                                    .frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(course.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Text("\(course.id)\(course.teacherSummary.isEmpty ? "" : "・" + course.teacherSummary)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 2)
                            .tag(SidebarDestination.course(course))
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            // Footer: Account status + folder + logout
            VStack(alignment: .leading, spacing: 8) {
                if let profile = appState.userProfile {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(AppTheme.success)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(profile.givenName)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text(profile.account)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            appState.chooseDownloadDirectory()
                        } label: {
                            Image(systemName: "folder.badge.gearshape")
                        }
                        .buttonStyle(.borderless)
                        .help("變更下載資料夾（目前：\(appState.downloadRootDirectory.path)）")

                        Button {
                            Task { await appState.logout() }
                        } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(.borderless)
                        .help("登出帳號")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appState.sidebarSelection {
        case .course(let course):
            CourseMaterialsView(course: course, downloadManager: appState.downloadManager)
        case .timetable, .none:
            TimetableView()
        }
    }
}
