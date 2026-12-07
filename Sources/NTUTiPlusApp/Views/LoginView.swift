import SwiftUI

public struct LoginView: View {
    @EnvironmentObject private var appState: AppState

    @State private var account: String = ""
    @State private var password: String = ""
    @State private var rememberInKeychain: Bool = true
    @FocusState private var focusedField: Field?

    private enum Field {
        case account
        case password
    }

    public init() {}

    public var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                // Left identity panel
                VStack(alignment: .leading, spacing: 20) {
                    Spacer()
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundStyle(AppTheme.accent)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("NTUT i-Plus 下載器")
                            .font(.system(size: 24, weight: .semibold))
                        Text("依學期課表快速瀏覽課程，勾選下載 i-Plus 教材文件與上課錄影。")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider()
                        .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 10) {
                        featureRow(icon: "key.fill", text: "Keychain 安全保存憑證，自動維持單一 Session 登入")
                        featureRow(icon: "calendar", text: "支援歷年學期切換、週課表網格與課程導航列")
                        featureRow(icon: "film", text: "支援 istream 課程錄影串流下載（預設 channel=2）")
                    }

                    Spacer()
                    Text("基於 NEO-TAT 架構實作・僅與北科官方伺服器直接連線")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(36)
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))

                Divider()

                // Right login form
                VStack(alignment: .leading, spacing: 20) {
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("登入北科入口網")
                            .font(.system(size: 20, weight: .semibold))
                        Text("請使用國立臺北科技大學校園入口網帳號密碼")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("學號 / 帳號")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("例如：111590001", text: $account)
                                .textFieldStyle(.roundedBorder)
                                .focused($focusedField, equals: .account)
                                .onSubmit { focusedField = .password }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("密碼")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            SecureField("請輸入入口網密碼", text: $password)
                                .textFieldStyle(.roundedBorder)
                                .focused($focusedField, equals: .password)
                                .onSubmit { submitLogin() }
                        }

                        Toggle("記住登入狀態（存於 macOS Keychain）", isOn: $rememberInKeychain)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))
                    }

                    if let error = appState.loginError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AppTheme.error)
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.error)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.error.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                    Button(action: submitLogin) {
                        HStack(spacing: 8) {
                            if appState.isLoggingIn {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(appState.isLoggingIn ? "正在驗證入口網..." : "登入")
                                .font(.system(size: 13.5, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .disabled(appState.isLoggingIn || account.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)

                    Spacer()
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            focusedField = .account
        }
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 16)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func submitLogin() {
        guard !appState.isLoggingIn else { return }
        Task {
            await appState.login(account: account, password: password, remember: rememberInKeychain)
        }
    }
}
