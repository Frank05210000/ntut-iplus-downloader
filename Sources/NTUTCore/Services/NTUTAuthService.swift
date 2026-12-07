import Foundation

public enum NTUTAuthError: Error, LocalizedError, Equatable {
    case invalidCredentials(String)
    case accountLocked(String)
    case passwordExpired(String)
    case missingStoredCredentials
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials(let msg):
            return msg.isEmpty ? "帳號或密碼錯誤，請重新確認" : msg
        case .accountLocked(let msg):
            return msg.isEmpty ? "帳號已被鎖定，請至北科入口網解鎖" : msg
        case .passwordExpired(let msg):
            return msg.isEmpty ? "密碼已過期，請先至北科入口網更新密碼" : msg
        case .missingStoredCredentials:
            return "尚未登入或本機未儲存登入憑證"
        case .serverError(let msg):
            return msg.isEmpty ? "北科入口網連線失敗，請稍後再試" : msg
        }
    }
}

public actor NTUTAuthService {
    public static let portalHost = "https://app.ntut.edu.tw/"
    private static let loginURL = "\(portalHost)login.do"
    private static let sessionCheckURL = "\(portalHost)sessionCheckApp.do"

    private let httpClient: NTUTHTTPClient
    private let keychain: KeychainStore

    public private(set) var currentProfile: UserProfile?
    public private(set) var isPortalLoggedIn: Bool = false

    public init(httpClient: NTUTHTTPClient, keychain: KeychainStore = .shared) {
        self.httpClient = httpClient
        self.keychain = keychain
    }

    public func login(account: String, password: String, rememberInKeychain: Bool) async throws -> UserProfile {
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty, !password.isEmpty else {
            throw NTUTAuthError.invalidCredentials("請輸入學號與密碼")
        }

        let response = try await httpClient.postForm(
            Self.loginURL,
            form: [
                "muid": trimmedAccount,
                "mpassword": password,
                "forceMobile": "app"
            ],
            referer: Self.portalHost,
            userAgent: NTUTHTTPClient.mobileAppUserAgent
        )

        let rawText = response.string().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let jsonData = rawText.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw NTUTAuthError.serverError("入口網回傳格式異常（HTTP \(response.statusCode)）")
        }

        let successValue = json["success"]
        let isSuccess = (successValue as? Bool == true)
            || ((successValue as? String)?.lowercased() == "true")

        if !isSuccess {
            let errorMsg = (json["errorMsg"] as? String)
                ?? (json["returnMsg"] as? String)
                ?? ""
            if errorMsg.contains("鎖") || errorMsg.lowercased().contains("lock") {
                throw NTUTAuthError.accountLocked(errorMsg)
            }
            if errorMsg.contains("過期") || errorMsg.lowercased().contains("expired") {
                throw NTUTAuthError.passwordExpired(errorMsg)
            }
            throw NTUTAuthError.invalidCredentials(errorMsg)
        }

        let givenName = (json["givenName"] as? String)
            ?? (json["userNaturalName"] as? String)
            ?? trimmedAccount
        let mail = (json["userMail"] as? String) ?? ""

        let profile = UserProfile(account: trimmedAccount, givenName: givenName, email: mail)
        self.currentProfile = profile
        self.isPortalLoggedIn = true

        if rememberInKeychain {
            try? keychain.save(account: trimmedAccount, password: password)
        }
        return profile
    }

    /// Checks whether the current single-session cookie on `app.ntut.edu.tw` is still alive.
    public func checkSessionAlive() async -> Bool {
        do {
            let response = try await httpClient.get(
                Self.sessionCheckURL,
                referer: Self.portalHost,
                userAgent: NTUTHTTPClient.mobileAppUserAgent
            )
            let body = response.string().trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = body.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let alive = json["sessionAlive"] as? Bool {
                    return alive
                }
                if let success = json["success"] as? Bool {
                    return success
                }
                if let successStr = json["success"] as? String {
                    return successStr.lowercased() == "true"
                }
            }
            return response.statusCode == 200 && body.lowercased().contains("true")
        } catch {
            return false
        }
    }

    /// Ensures the portal session is alive; if expired or hijacked by another device,
    /// transparently re-authenticates using Keychain credentials.
    /// Returns `true` if a fresh login was performed (meaning sub-systems need SSO again).
    @discardableResult
    public func ensurePortalSession() async throws -> Bool {
        if isPortalLoggedIn {
            if await checkSessionAlive() {
                return false
            }
        }

        guard let creds = keychain.load() else {
            isPortalLoggedIn = false
            throw NTUTAuthError.missingStoredCredentials
        }

        _ = try await login(account: creds.account, password: creds.password, rememberInKeychain: true)
        return true
    }

    public func tryAutoLogin() async throws -> UserProfile? {
        guard let creds = keychain.load() else {
            return nil
        }
        return try await login(account: creds.account, password: creds.password, rememberInKeychain: true)
    }

    public func logout() {
        isPortalLoggedIn = false
        currentProfile = nil
        httpClient.clearCookies()
        keychain.clear()
    }
}
