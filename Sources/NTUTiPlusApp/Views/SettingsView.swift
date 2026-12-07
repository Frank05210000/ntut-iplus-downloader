import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var customChannel: String = ""

    public init() {}

    public var body: some View {
        Form {
            Section("下載位置") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.downloadRootDirectory.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("整理格式：<下載資料夾>/<學期>/<課程名稱>/<檔名>（已存在自動跳過）")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("變更...") {
                        appState.chooseDownloadDirectory()
                    }
                    Button("打開") {
                        appState.revealInFinder(appState.downloadRootDirectory)
                    }
                }
            }

            Section("影片串流軌道（istream.ntut.edu.tw）") {
                Picker("預設下載軌道", selection: $appState.preferredVideoChannel) {
                    Text("Channel 2（預設：投影片／主畫面）").tag("2")
                    Text("Channel 1（教室鏡頭畫面）").tag("1")
                }
                .pickerStyle(.radioGroup)

                HStack {
                    Text("目標串流端點：")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("https://istream.ntut.edu.tw/videoplayer/lectureStream.php?channel=\(appState.preferredVideoChannel)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Section("登入狀態與快取") {
                if let profile = appState.userProfile {
                    HStack {
                        Text("目前帳號：\(profile.givenName)（\(profile.account)）")
                        Spacer()
                        Button("清除 Cookie 快取") {
                            Task { await appState.clearCookiesOnly() }
                        }
                        Button("登出並清除 Keychain", role: .destructive) {
                            Task { await appState.logout() }
                        }
                    }
                } else {
                    Text("尚未登入")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 320)
    }
}
