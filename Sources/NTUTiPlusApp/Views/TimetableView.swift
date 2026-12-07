import NTUTCore
import SwiftUI

public struct TimetableView: View {
    @EnvironmentObject private var appState: AppState

    private static let allPeriods = ["1", "2", "3", "4", "N", "5", "6", "7", "8", "9", "A", "B", "C", "D"]
    private static let periodTimes: [String: String] = [
        "1": "08:10", "2": "09:10", "3": "10:10", "4": "11:10",
        "N": "12:10",
        "5": "13:10", "6": "14:10", "7": "15:10", "8": "16:10",
        "9": "17:10", "A": "18:30", "B": "19:20", "C": "20:10", "D": "21:00"
    ]

    public init() {}

    private var visibleWeekdays: [Weekday] {
        var days: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let hasSat = appState.courses.contains { !($0.schedule[.saturday] ?? []).isEmpty }
        let hasSun = appState.courses.contains { !($0.schedule[.sunday] ?? []).isEmpty }
        if hasSat { days.append(.saturday) }
        if hasSun { days.append(.sunday) }
        return days
    }

    private var visiblePeriods: [String] {
        let scheduledSet = Set(appState.courses.flatMap { $0.schedule.values.flatMap { $0 } })
        var lastIndex = 8 // default show at least 1..9 (index 0..9 includes N)
        for (idx, code) in Self.allPeriods.enumerated() {
            if scheduledSet.contains(code), idx > lastIndex {
                lastIndex = idx
            }
        }
        return Array(Self.allPeriods.prefix(lastIndex + 1))
    }

    private var unscheduledCourses: [Course] {
        appState.courses.filter { $0.schedule.values.allSatisfy(\.isEmpty) }
    }

    private func course(at day: Weekday, period: String) -> Course? {
        appState.courses.first { course in
            course.schedule[day]?.contains(period) == true
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if appState.isLoadingCourses {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在讀取本學期課表...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = appState.courseError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28))
                        .foregroundStyle(AppTheme.error)
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Button("重新整理") {
                        Task { await appState.loadSemestersAndCourses() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if appState.courses.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                    Text("本學期尚無課程資料")
                        .font(.system(size: 14, weight: .medium))
                    Text("請從左側切換其他學期，或點擊右上角重新整理。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        timetableGrid

                        if !unscheduledCourses.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("無固定節次課程")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                                    ForEach(unscheduledCourses) { course in
                                        courseCard(course)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(appState.selectedSemester?.displayName ?? "本學期課表")
                    .font(.system(size: 18, weight: .semibold))
                Text("點擊任一課程格子或左側課程名稱，即可進入勾選下載 i-Plus 教材與影片")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task {
                    if let sem = appState.selectedSemester {
                        await appState.loadCourses(for: sem)
                    } else {
                        await appState.loadSemestersAndCourses()
                    }
                }
            } label: {
                Label("重新整理", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var timetableGrid: some View {
        let days = visibleWeekdays
        let periods = visiblePeriods

        return VStack(spacing: 0) {
            // Column header row
            HStack(spacing: 0) {
                Text("節次")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 64, height: 32)
                    .background(Color(nsColor: .controlBackgroundColor))

                ForEach(days, id: \.self) { day in
                    Divider()
                    Text(day.shortLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Color(nsColor: .controlBackgroundColor))
                }
            }

            Divider()

            // Period rows
            ForEach(periods, id: \.self) { period in
                HStack(spacing: 0) {
                    VStack(spacing: 2) {
                        Text(period)
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                        if let time = Self.periodTimes[period] {
                            Text(time)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                        }
                    }
                    .frame(width: 64, height: 64)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))

                    ForEach(days, id: \.self) { day in
                        Divider()
                        ZStack {
                            if let course = course(at: day, period: period) {
                                courseCell(course)
                            } else {
                                Color.clear
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
                    }
                }
                Divider()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private func courseCell(_ course: Course) -> some View {
        let tint = AppTheme.courseTint(for: course.id)
        return Button {
            appState.sidebarSelection = .course(course)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !course.classroomSummary.isEmpty {
                    Text(course.classroomSummary)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tint.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(tint.opacity(0.32), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .padding(3)
        }
        .buttonStyle(.plain)
        .help("\(course.name)（\(course.id)）\(course.teacherSummary.isEmpty ? "" : "・" + course.teacherSummary)")
    }

    private func courseCard(_ course: Course) -> some View {
        let tint = AppTheme.courseTint(for: course.id)
        return Button {
            appState.sidebarSelection = .course(course)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text("\(course.id) \(course.teacherSummary.isEmpty ? "" : "・" + course.teacherSummary)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(tint.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(tint.opacity(0.28), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
