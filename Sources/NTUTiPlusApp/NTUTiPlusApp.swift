import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct NTUTiPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("NTUT i-Plus 教材下載器") {
            Group {
                if appState.isRestoringSession {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在恢復北科入口網登入狀態...")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                } else if appState.isAuthenticated {
                    MainSplitView()
                } else {
                    LoginView()
                }
            }
            .environmentObject(appState)
            .frame(minWidth: 1080, minHeight: 700)
            .task {
                await appState.bootstrap()
            }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1220, height: 780)

        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}
