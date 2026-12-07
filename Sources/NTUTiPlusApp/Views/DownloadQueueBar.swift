import NTUTCore
import SwiftUI

public struct DownloadQueueBar: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var downloadManager: DownloadManager

    @State private var isExpanded: Bool = true

    public init(downloadManager: DownloadManager) {
        self.downloadManager = downloadManager
    }

    public var body: some View {
        if !downloadManager.tasks.isEmpty {
            VStack(spacing: 0) {
                Divider()

                // Header bar
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 12)
                            Text("下載佇列")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                    }
                    .buttonStyle(.plain)

                    let active = downloadManager.activeCount
                    Group {
                        if active > 0 {
                            Text("進行中 \(active) 項")
                                .foregroundStyle(AppTheme.accent)
                        } else {
                            Text("共 \(downloadManager.tasks.count) 項")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .frame(width: 90, alignment: .leading)

                    Spacer()

                    Button("開啟下載根目錄") {
                        appState.revealInFinder(appState.downloadRootDirectory)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))

                    Button("清除已完成") {
                        downloadManager.clearFinished()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
                    .disabled(downloadManager.tasks.allSatisfy { !$0.status.isTerminal })
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(nsColor: .controlBackgroundColor))

                if isExpanded {
                    Divider()
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(downloadManager.tasks) { item in
                                queueRow(item)
                                Divider()
                            }
                        }
                    }
                    .frame(height: min(CGFloat(downloadManager.tasks.count) * 44, 176))
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
    }

    private func queueRow(_ item: DownloadTaskItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.resolvedKind == .video ? "film.fill" : "doc.fill")
                .font(.system(size: 12))
                .foregroundStyle(item.resolvedKind == .video ? AppTheme.videoBadge : AppTheme.accent)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.material.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("\(item.semester.folderName) / \(item.course.name)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            statusTrailing(item)
                .frame(width: 280, alignment: .trailing)
                .transaction { $0.animation = nil }
        }
        .frame(height: 43)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func statusTrailing(_ item: DownloadTaskItem) -> some View {
        switch item.status {
        case .queued:
            HStack(spacing: 8) {
                Text(item.resolvedKind == .video ? "影片佇列等待中" : "排隊中")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Button("取消") {
                    downloadManager.cancelTask(id: item.id)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            }
        case .resolving:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("解析中...")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .downloading(let received, let total):
            HStack(spacing: 8) {
                if total > 0 {
                    ProgressView(value: Double(received), total: Double(total))
                        .frame(width: 100)
                    Text("\(AppTheme.formatBytes(received)) / \(AppTheme.formatBytes(total))")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 136, alignment: .trailing)
                } else {
                    ProgressView().controlSize(.mini)
                    Text(AppTheme.formatBytes(received))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .trailing)
                }
                Button {
                    downloadManager.cancelTask(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("取消下載")
            }
        case .skipped(let url):
            HStack(spacing: 8) {
                Text("已存在（跳過）")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.skipped)
                Button("在 Finder 顯示") {
                    appState.revealInFinder(url)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            }
        case .completed(let url):
            HStack(spacing: 8) {
                Label("完成", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.success)
                Button("在 Finder 顯示") {
                    appState.revealInFinder(url)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            }
        case .failed(let message):
            HStack(spacing: 8) {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.error)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 210, alignment: .trailing)
                    .help(message)
                Button("重試") {
                    downloadManager.retryTask(id: item.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        case .cancelled:
            HStack(spacing: 8) {
                Text("已取消")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Button("重試") {
                    downloadManager.retryTask(id: item.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }
}
