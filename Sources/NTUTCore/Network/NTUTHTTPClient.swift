import Foundation

public enum NTUTHTTPError: Error, LocalizedError {
    case invalidURL(String)
    case nonHTTPResponse
    case httpError(statusCode: Int, url: String)
    case decodingError

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "無效的網址：\(url)"
        case .nonHTTPResponse:
            return "伺服器未回傳有效的 HTTP 回應"
        case .httpError(let statusCode, let url):
            return "HTTP 錯誤（\(statusCode)）：\(url)"
        case .decodingError:
            return "無法解析伺服器回應編碼"
        }
    }
}

public struct HTTPResponseData: Sendable {
    public let data: Data
    public let statusCode: Int
    public let url: URL
    public let headers: [String: String]

    public var locationHeader: String? {
        headers.first { $0.key.lowercased() == "location" }?.value
    }

    public var contentDisposition: String? {
        headers.first { $0.key.lowercased() == "content-disposition" }?.value
    }

    public var contentType: String? {
        headers.first { $0.key.lowercased() == "content-type" }?.value
    }

    public func string(big5: Bool = false) -> String {
        if big5 {
            let cfEncoding = CFStringEncodings.big5.rawValue
            let nsEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEncoding))
            if let decoded = String(data: data, encoding: String.Encoding(rawValue: nsEncoding)) {
                return decoded
            }
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }
}

/// Filters out malformed NTUT load-balancer cookies (e.g. `BIGipServerVPFl/...`)
/// whose names contain `/` and break standard HTTP cookie parsers.
public enum CookieFilter {
    public static func isBlockedCookieName(_ name: String) -> Bool {
        name.range(of: "BIGipServer", options: .caseInsensitive) != nil
    }

    public static func filterCookies(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        cookies.filter { !isBlockedCookieName($0.name) }
    }
}

/// Persists cookies to disk as JSON and filters out blocked school cookies.
public final class PersistedCookieJar: @unchecked Sendable {
    private struct SerializableCookie: Codable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let expiresDate: Date?
        let isSecure: Bool
    }

    private let lock = NSLock()
    private var cookies: [HTTPCookie] = []
    private let storageURL: URL?

    public init(storageURL: URL? = PersistedCookieJar.defaultStorageURL()) {
        self.storageURL = storageURL
        loadFromDisk()
    }

    public static func defaultStorageURL() -> URL? {
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("NTUTiPlusDownloader", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("cookies.json")
    }

    public func storeCookies(from response: HTTPURLResponse, for url: URL) {
        var stringHeaders: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let k = key as? String, let v = value as? String {
                stringHeaders[k] = v
            }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        let allowed = CookieFilter.filterCookies(parsed)
        guard !allowed.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }
        for newCookie in allowed {
            cookies.removeAll {
                $0.name == newCookie.name
                    && $0.domain.lowercased() == newCookie.domain.lowercased()
                    && $0.path == newCookie.path
            }
            if let exp = newCookie.expiresDate, exp <= Date() {
                continue
            }
            cookies.append(newCookie)
        }
        saveToDiskLocked()
    }

    public func cookieHeader(for url: URL) -> String? {
        let matching = matchingCookies(for: url)
        guard !matching.isEmpty else { return nil }
        return matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    public func matchingCookies(for url: URL) -> [HTTPCookie] {
        guard let host = url.host?.lowercased() else { return [] }
        let path = url.path.isEmpty ? "/" : url.path
        let isHTTPS = url.scheme?.lowercased() == "https"
        let now = Date()

        lock.lock()
        defer { lock.unlock() }

        return cookies.filter { cookie in
            if let exp = cookie.expiresDate, exp <= now {
                return false
            }
            if cookie.isSecure && !isHTTPS {
                return false
            }
            let cookieDomain = cookie.domain.lowercased()
            let domainMatches: Bool
            if cookieDomain.hasPrefix(".") {
                let bare = String(cookieDomain.dropFirst())
                domainMatches = host == bare || host.hasSuffix(cookieDomain)
            } else {
                domainMatches = host == cookieDomain || host.hasSuffix("." + cookieDomain)
            }
            guard domainMatches else { return false }
            return path.hasPrefix(cookie.path) || cookie.path == "/"
        }
    }

    public func deleteAll() {
        lock.lock()
        cookies.removeAll()
        if let storageURL {
            try? FileManager.default.removeItem(at: storageURL)
        }
        lock.unlock()
    }

    private func loadFromDisk() {
        guard let storageURL,
              let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SerializableCookie].self, from: data) else {
            return
        }

        let now = Date()
        var loaded: [HTTPCookie] = []
        for item in decoded {
            if CookieFilter.isBlockedCookieName(item.name) { continue }
            if let exp = item.expiresDate, exp <= now { continue }
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: item.name,
                .value: item.value,
                .domain: item.domain,
                .path: item.path
            ]
            if let exp = item.expiresDate {
                props[.expires] = exp
            }
            if item.isSecure {
                props[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: props) {
                loaded.append(cookie)
            }
        }
        lock.lock()
        cookies = loaded
        lock.unlock()
    }

    private func saveToDiskLocked() {
        guard let storageURL else { return }
        let serializable = cookies.map {
            SerializableCookie(
                name: $0.name,
                value: $0.value,
                domain: $0.domain,
                path: $0.path,
                expiresDate: $0.expiresDate,
                isSecure: $0.isSecure
            )
        }
        if let data = try? JSONEncoder().encode(serializable) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public final class NTUTHTTPClient: @unchecked Sendable {
    public static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    public static let mobileAppUserAgent = "Direk android App"

    public let cookieJar: PersistedCookieJar
    private let session: URLSession
    private let noRedirectSession: URLSession
    private let noRedirectDelegate = NoRedirectDelegate()

    private let refererLock = NSLock()
    private var lastReferer: String = "https://nportal.ntut.edu.tw"

    public init(cookieJar: PersistedCookieJar = PersistedCookieJar()) {
        self.cookieJar = cookieJar

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 3600

        self.session = URLSession(configuration: config)
        self.noRedirectSession = URLSession(
            configuration: config,
            delegate: noRedirectDelegate,
            delegateQueue: nil
        )
    }

    public func clearCookies() {
        cookieJar.deleteAll()
        refererLock.lock()
        lastReferer = "https://nportal.ntut.edu.tw"
        refererLock.unlock()
    }

    public func get(
        _ urlString: String,
        query: [String: String]? = nil,
        referer: String? = nil,
        userAgent: String = NTUTHTTPClient.desktopUserAgent,
        followRedirects: Bool = true
    ) async throws -> HTTPResponseData {
        guard var components = URLComponents(string: urlString) else {
            throw NTUTHTTPError.invalidURL(urlString)
        }
        if let query, !query.isEmpty {
            var items = components.queryItems ?? []
            for (k, v) in query {
                items.append(URLQueryItem(name: k, value: v))
            }
            components.queryItems = items
        }
        guard let url = components.url else {
            throw NTUTHTTPError.invalidURL(urlString)
        }

        return try await performRequest(
            url: url,
            method: "GET",
            body: nil,
            contentType: nil,
            referer: referer,
            userAgent: userAgent,
            followRedirects: followRedirects
        )
    }

    public func postForm(
        _ urlString: String,
        form: [String: String],
        referer: String? = nil,
        userAgent: String = NTUTHTTPClient.desktopUserAgent,
        followRedirects: Bool = true
    ) async throws -> HTTPResponseData {
        guard let url = URL(string: urlString) else {
            throw NTUTHTTPError.invalidURL(urlString)
        }
        let bodyString = Self.formURLEncode(form)
        return try await performRequest(
            url: url,
            method: "POST",
            body: bodyString.data(using: .utf8),
            contentType: "application/x-www-form-urlencoded; charset=utf-8",
            referer: referer,
            userAgent: userAgent,
            followRedirects: followRedirects
        )
    }

    public func postRaw(
        _ urlString: String,
        body: String,
        contentType: String = "application/x-www-form-urlencoded; charset=utf-8",
        referer: String? = nil,
        userAgent: String = NTUTHTTPClient.desktopUserAgent,
        followRedirects: Bool = true
    ) async throws -> HTTPResponseData {
        guard let url = URL(string: urlString) else {
            throw NTUTHTTPError.invalidURL(urlString)
        }
        return try await performRequest(
            url: url,
            method: "POST",
            body: body.data(using: .utf8),
            contentType: contentType,
            referer: referer,
            userAgent: userAgent,
            followRedirects: followRedirects
        )
    }

    /// Streams a URL directly to a local file using chunked URLSessionDataDelegate callbacks
    /// (zero byte-by-byte overhead) with time-throttled progress reporting (max ~5 updates/sec).
    public func downloadToFile(
        urlString: String,
        destinationURL: URL,
        referer: String? = nil,
        userAgent: String = NTUTHTTPClient.desktopUserAgent,
        onProgress: @escaping @Sendable (_ receivedBytes: Int64, _ expectedBytes: Int64) -> Void
    ) async throws -> (finalURL: URL, headers: [String: String]) {
        guard let initialURL = URL(string: urlString).map(Self.upgradeNTUTSchemeIfNeeded) else {
            throw NTUTHTTPError.invalidURL(urlString)
        }

        let parentDir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        let partURL = destinationURL.appendingPathExtension("part")
        if FileManager.default.fileExists(atPath: partURL.path) {
            try? FileManager.default.removeItem(at: partURL)
        }

        let delegate = ChunkedDownloadDelegate(
            initialURL: initialURL,
            partURL: partURL,
            referer: referer ?? getLastReferer(),
            userAgent: userAgent,
            cookieJar: cookieJar,
            onProgress: onProgress
        )

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 7200

        let downloadSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { downloadSession.invalidateAndCancel() }

        let result: (finalURL: URL, headers: [String: String]) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(session: downloadSession, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.moveItem(at: partURL, to: destinationURL)
        return result
    }

    private func performRequest(
        url: URL,
        method: String,
        body: Data?,
        contentType: String?,
        referer: String?,
        userAgent: String,
        followRedirects: Bool
    ) async throws -> HTTPResponseData {
        var currentURL = Self.upgradeNTUTSchemeIfNeeded(url)
        var currentMethod = method
        var currentBody = body
        var currentContentType = contentType
        var currentReferer = referer ?? getLastReferer()
        var redirects = 0

        while true {
            var request = URLRequest(url: currentURL)
            request.httpMethod = currentMethod
            request.httpBody = currentBody
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("1", forHTTPHeaderField: "Upgrade-Insecure-Requests")
            request.setValue(currentReferer, forHTTPHeaderField: "Referer")
            if let currentContentType {
                request.setValue(currentContentType, forHTTPHeaderField: "Content-Type")
            }
            if let cookieHeader = cookieJar.cookieHeader(for: currentURL) {
                request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }

            // Always use noRedirectSession so we manually store cookies at every redirect hop!
            let (data, response) = try await noRedirectSession.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw NTUTHTTPError.nonHTTPResponse
            }

            cookieJar.storeCookies(from: httpResponse, for: currentURL)
            setLastReferer(currentURL.absoluteString)

            if followRedirects,
               (300...399).contains(httpResponse.statusCode),
               let location = httpResponse.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL,
               redirects < 8 {
                redirects += 1
                currentReferer = currentURL.absoluteString
                currentURL = Self.upgradeNTUTSchemeIfNeeded(nextURL)
                if httpResponse.statusCode == 301 || httpResponse.statusCode == 302 || httpResponse.statusCode == 303 {
                    currentMethod = "GET"
                    currentBody = nil
                    currentContentType = nil
                }
                continue
            }

            var headers: [String: String] = [:]
            for (k, v) in httpResponse.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    headers[ks] = vs
                }
            }

            return HTTPResponseData(
                data: data,
                statusCode: httpResponse.statusCode,
                url: currentURL,
                headers: headers
            )
        }
    }

    private func getLastReferer() -> String {
        refererLock.lock()
        defer { refererLock.unlock() }
        return lastReferer
    }

    private func setLastReferer(_ value: String) {
        refererLock.lock()
        lastReferer = value
        refererLock.unlock()
    }

    public static func upgradeNTUTSchemeIfNeeded(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              host.hasSuffix("ntut.edu.tw"),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        comps.scheme = "https"
        return comps.url ?? url
    }

    public static func formURLEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=/?#:")
        return params
            .sorted { $0.key < $1.key }
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
    }
}

private final class ChunkedDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let initialURL: URL
    private let partURL: URL
    private let referer: String
    private let userAgent: String
    private let cookieJar: PersistedCookieJar
    private let onProgress: @Sendable (Int64, Int64) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<(finalURL: URL, headers: [String: String]), Error>?
    private var dataTask: URLSessionDataTask?
    private var fileHandle: FileHandle?
    private var expectedBytes: Int64 = -1
    private var receivedBytes: Int64 = 0
    private var lastReportTime: TimeInterval = 0
    private var finalURL: URL
    private var responseHeaders: [String: String] = [:]
    private var redirectCount = 0
    private var isCancelled = false

    init(
        initialURL: URL,
        partURL: URL,
        referer: String,
        userAgent: String,
        cookieJar: PersistedCookieJar,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void
    ) {
        self.initialURL = initialURL
        self.finalURL = initialURL
        self.partURL = partURL
        self.referer = referer
        self.userAgent = userAgent
        self.cookieJar = cookieJar
        self.onProgress = onProgress
    }

    func start(
        session: URLSession,
        continuation: CheckedContinuation<(finalURL: URL, headers: [String: String]), Error>
    ) {
        lock.lock()
        self.continuation = continuation
        if isCancelled {
            lock.unlock()
            finish(with: .failure(CancellationError()))
            return
        }
        var request = URLRequest(url: initialURL)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        if let cookieHeader = cookieJar.cookieHeader(for: initialURL) {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        let task = session.dataTask(with: request)
        self.dataTask = task
        lock.unlock()
        task.resume()
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let task = dataTask
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let currentURL = task.currentRequest?.url {
            cookieJar.storeCookies(from: response, for: currentURL)
        }
        guard redirectCount < 5, let rawNextURL = request.url else {
            completionHandler(nil)
            return
        }
        redirectCount += 1
        let upgradedURL = NTUTHTTPClient.upgradeNTUTSchemeIfNeeded(rawNextURL)
        var nextReq = URLRequest(url: upgradedURL)
        nextReq.httpMethod = "GET"
        nextReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        nextReq.setValue(task.currentRequest?.url?.absoluteString ?? referer, forHTTPHeaderField: "Referer")
        if let cookieHeader = cookieJar.cookieHeader(for: upgradedURL) {
            nextReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        completionHandler(nextReq)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(with: .failure(NTUTHTTPError.nonHTTPResponse))
            return
        }

        let url = httpResponse.url ?? dataTask.currentRequest?.url ?? initialURL
        cookieJar.storeCookies(from: httpResponse, for: url)

        guard (200...299).contains(httpResponse.statusCode) else {
            completionHandler(.cancel)
            finish(with: .failure(NTUTHTTPError.httpError(statusCode: httpResponse.statusCode, url: url.absoluteString)))
            return
        }

        FileManager.default.createFile(atPath: partURL.path, contents: nil)
        do {
            let handle = try FileHandle(forWritingTo: partURL)
            var headers: [String: String] = [:]
            for (k, v) in httpResponse.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    headers[ks] = vs
                }
            }
            lock.lock()
            self.fileHandle = handle
            self.finalURL = url
            self.responseHeaders = headers
            self.expectedBytes = httpResponse.expectedContentLength
            self.lastReportTime = Date().timeIntervalSince1970
            lock.unlock()
            completionHandler(.allow)
        } catch {
            completionHandler(.cancel)
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard let handle = fileHandle else {
            lock.unlock()
            return
        }
        do {
            try handle.write(contentsOf: data)
            receivedBytes += Int64(data.count)
            let now = Date().timeIntervalSince1970
            let shouldReport = (now - lastReportTime) >= 0.2
            let currentReceived = receivedBytes
            let currentExpected = expectedBytes
            if shouldReport {
                lastReportTime = now
            }
            lock.unlock()
            if shouldReport {
                onProgress(currentReceived, currentExpected)
            }
        } catch {
            lock.unlock()
            dataTask.cancel()
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                finish(with: .failure(CancellationError()))
            } else {
                finish(with: .failure(error))
            }
            return
        }

        lock.lock()
        let finalReceived = receivedBytes
        let finalExpected = max(expectedBytes, receivedBytes)
        let url = finalURL
        let headers = responseHeaders
        lock.unlock()

        onProgress(finalReceived, finalExpected)
        finish(with: .success((url, headers)))
    }

    private func finish(with result: Result<(finalURL: URL, headers: [String: String]), Error>) {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let cont = continuation
        continuation = nil
        lock.unlock()

        try? handle?.close()
        if case .failure = result {
            try? FileManager.default.removeItem(at: partURL)
        }
        cont?.resume(with: result)
    }
}
