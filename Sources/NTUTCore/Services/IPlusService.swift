import Foundation
import SwiftSoup

public enum IPlusServiceError: Error, LocalizedError {
    case ssoIndexFailed
    case ssoRedirectFailed
    case courseNotFoundInIPlus(String)
    case cidNotFound
    case fetchResourceFormNotFound
    case resolveURLFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ssoIndexFailed:
            return "無法取得 i-Plus SSO 登入表單"
        case .ssoRedirectFailed:
            return "i-Plus OAuth 跳轉失敗，請稍後重試"
        case .courseNotFoundInIPlus(let courseId):
            return "在 i-Plus 課程選單中找不到課號 \(courseId)（可能尚未開課或無存取權限）"
        case .cidNotFound:
            return "無法取得課程教材路徑編號（cid）"
        case .fetchResourceFormNotFound:
            return "無法解析教材表單參數（fetchResourceForm）"
        case .resolveURLFailed(let title):
            return "無法解析「\(title)」的真實下載連結"
        }
    }
}

public struct PreparedVideoStream: Sendable {
    public let streamURL: URL
    public let referer: String
    public let availableChannels: [VideoChannelOption]
    public let selectedChannelName: String
}

public actor IPlusService {
    public static let baseURL = "https://istudy.ntut.edu.tw/"
    public static let istreamVideoBaseURL = "https://istream.ntut.edu.tw/videoplayer/"
    private static let ssoLoginURL = "\(NTUTAuthService.portalHost)ssoIndex.do"
    private static let sysbarURL = "\(baseURL)learn/mooc_sysbar.php"
    private static let gotoCourseURL = "\(baseURL)learn/goto_course.php"
    private static let launchURL = "\(baseURL)learn/path/launch.php"
    private static let pathtreeURL = "\(baseURL)learn/path/pathtree.php"
    private static let scormLoadURL = "\(baseURL)learn/path/SCORM_loadCA.php"
    private static let scormFetchURL = "\(baseURL)learn/path/SCORM_fetchResource.php"

    private let httpClient: NTUTHTTPClient
    private let authService: NTUTAuthService
    private var isLoggedIn = false
    private var selectedCourseId: String?

    public init(httpClient: NTUTHTTPClient, authService: NTUTAuthService) {
        self.httpClient = httpClient
        self.authService = authService
    }

    public func resetSession() {
        isLoggedIn = false
        selectedCourseId = nil
    }

    /// 3-step SSO ported directly from NEO-TAT/tat_flutter `ISchoolPlusConnector.login()`.
    public func ensureIPlusSession() async throws {
        let reloggedIn = try await authService.ensurePortalSession()
        if reloggedIn {
            isLoggedIn = false
            selectedCourseId = nil
        }
        guard !isLoggedIn else { return }

        // Step 1: GET ssoIndex.do (retry up to 5 times until ssoForm appears)
        var ssoHTML = ""
        for _ in 0..<5 {
            let nowMs = String(Int64(Date().timeIntervalSince1970 * 1000))
            let resp = try await httpClient.get(
                Self.ssoLoginURL,
                query: [
                    "apOu": "ischool_plus_oauth",
                    "datetime1": nowMs
                ]
            )
            let body = resp.string().trimmingCharacters(in: .whitespacesAndNewlines)
            if body.contains("ssoForm") {
                ssoHTML = body
                break
            }
            try await Task.sleep(nanoseconds: 120_000_000)
        }
        guard !ssoHTML.isEmpty else {
            throw IPlusServiceError.ssoIndexFailed
        }

        let doc = try SwiftSoup.parse(ssoHTML)
        guard let form = try doc.select("form").first() else {
            throw IPlusServiceError.ssoIndexFailed
        }
        let action = try form.attr("action")
        var oauthData: [String: String] = [:]
        for input in try doc.select("input").array() {
            let name = try input.attr("name")
            let value = try input.attr("value")
            if !name.isEmpty {
                oauthData[name] = value
            }
        }

        let jumpURL = action.hasPrefix("http") ? action : "\(NTUTAuthService.portalHost)\(action)"

        // Step 2: POST oauth2Server.do -> expect 302 Location -> GET login2.php (retry if "lost")
        for _ in 0..<3 {
            let jumpResp = try await httpClient.postForm(
                jumpURL,
                form: oauthData,
                followRedirects: false
            )
            guard jumpResp.statusCode == 302, let location = jumpResp.locationHeader else {
                try await Task.sleep(nanoseconds: 150_000_000)
                continue
            }

            let login2Resp = try await httpClient.get(location, followRedirects: true)
            let login2Body = login2Resp.string()
            if login2Body.lowercased().contains("lost") {
                try await Task.sleep(nanoseconds: 150_000_000)
                continue
            }

            isLoggedIn = true
            return
        }

        throw IPlusServiceError.ssoRedirectFailed
    }

    /// Switches the server-side active course on `istudy.ntut.edu.tw`.
    public func selectCourse(courseId: String) async throws {
        try await ensureIPlusSession()

        let sysbarResp = try await httpClient.get(Self.sysbarURL)
        let doc = try SwiftSoup.parse(sysbarResp.string())

        guard let selCourse = try doc.getElementById("selcourse") else {
            // i-Plus session may have expired; retry SSO once
            isLoggedIn = false
            try await ensureIPlusSession()
            let retryResp = try await httpClient.get(Self.sysbarURL)
            let retryDoc = try SwiftSoup.parse(retryResp.string())
            guard let retrySel = try retryDoc.getElementById("selcourse") else {
                throw IPlusServiceError.courseNotFoundInIPlus(courseId)
            }
            try await performGotoCourse(selCourse: retrySel, courseId: courseId)
            return
        }

        try await performGotoCourse(selCourse: selCourse, courseId: courseId)
    }

    private func performGotoCourse(selCourse: Element, courseId: String) async throws {
        let options = try selCourse.select("option").array()
        var matchedValue: String?

        for option in options.dropFirst() {
            let text = try option.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if let lastPart = text.split(separator: "_").last,
               String(lastPart).trimmingCharacters(in: .whitespacesAndNewlines) == courseId {
                matchedValue = try option.attr("value")
                break
            }
        }

        // Fallback: match courseId anywhere in option text
        if matchedValue == nil {
            for option in options.dropFirst() {
                let text = try option.text()
                if text.contains(courseId) {
                    matchedValue = try option.attr("value")
                    break
                }
            }
        }

        guard let courseValue = matchedValue, !courseValue.isEmpty else {
            throw IPlusServiceError.courseNotFoundInIPlus(courseId)
        }

        let xml = "<manifest><ticket/><course_id>\(courseValue)</course_id><env/></manifest>"
        _ = try await httpClient.postRaw(
            Self.gotoCourseURL,
            body: xml,
            contentType: "application/xml; charset=utf-8"
        )
        selectedCourseId = courseId
    }

    /// Fetches all SCORM course materials for the given course ID.
    public func fetchMaterials(courseId: String) async throws -> [CourseMaterial] {
        try await selectCourse(courseId: courseId)

        let launchResp = try await httpClient.get(Self.launchURL)
        let launchHTML = launchResp.string()
        guard let cid = Self.extractCID(from: launchHTML) else {
            throw IPlusServiceError.cidNotFound
        }

        let treeResp = try await httpClient.get(Self.pathtreeURL, query: ["cid": cid])
        let treeDoc = try SwiftSoup.parse(treeResp.string())
        guard let fetchForm = try treeDoc.getElementById("fetchResourceForm") else {
            throw IPlusServiceError.fetchResourceFormNotFound
        }

        var basePostData: [String: String] = [
            "is_player": "",
            "href": "",
            "prev_href": "",
            "prev_node_id": "",
            "prev_node_title": "",
            "is_download": "",
            "begin_time": "",
            "course_id": "",
            "read_key": ""
        ]
        for input in try fetchForm.select("input").array() {
            let key = try input.attr("name")
            if basePostData.keys.contains(key) {
                basePostData[key] = try input.attr("value")
            }
        }

        let scormResp = try await httpClient.get(Self.scormLoadURL)
        return try Self.parseSCORMTree(xml: scormResp.string(), basePostData: basePostData)
    }

    /// Resolves a SCORM item's `postData` into its real download URL, Referer, and MaterialKind.
    public func resolveMaterial(_ material: CourseMaterial, courseId: String) async throws -> ResolvedMaterialResult {
        if selectedCourseId != courseId {
            try await selectCourse(courseId: courseId)
        }

        let cidParam = material.postData["course_id"] ?? ""
        let referer = "\(Self.pathtreeURL)?cid=\(cidParam)"

        let resp = try await httpClient.postForm(
            Self.scormFetchURL,
            form: material.postData,
            referer: referer,
            followRedirects: false
        )

        let parsed = Self.parseFetchResourceResponse(
            statusCode: resp.statusCode,
            body: resp.string(),
            locationHeader: resp.locationHeader
        )

        switch parsed {
        case .resolved(let result):
            return result
        case .pdfPreviewPage(let previewURL):
            let previewResp = try await httpClient.get(previewURL, referer: referer)
            guard let pdfURL = Self.parsePDFPreviewURL(html: previewResp.string()) else {
                throw IPlusServiceError.resolveURLFailed(material.title)
            }
            return ResolvedMaterialResult(url: pdfURL, referer: previewURL, kind: .pdf)
        case .failed:
            throw IPlusServiceError.resolveURLFailed(material.title)
        }
    }

    /// Loads the `istream.ntut.edu.tw` video player page to bind the lecture video to the server-side
    /// PHP session cookie, parses available `<source>` tracks, and returns the ready stream URL
    /// (defaulting to `https://istream.ntut.edu.tw/videoplayer/lectureStream.php?channel=2`).
    public func prepareVideoStream(
        videoPageURL: String,
        preferredChannel: String = "2"
    ) async throws -> PreparedVideoStream {
        let resp = try await httpClient.get(videoPageURL, followRedirects: true)
        let channels = Self.parseVideoChannels(html: resp.string())

        if let preferred = channels.first(where: { $0.channelNumber == preferredChannel }),
           let url = preferred.fullURL {
            return PreparedVideoStream(
                streamURL: url,
                referer: resp.url.absoluteString,
                availableChannels: channels,
                selectedChannelName: preferred.name
            )
        }

        // Direct fallback to lectureStream.php?channel=<preferredChannel> as requested
        let fallbackURL = URL(string: "\(Self.istreamVideoBaseURL)lectureStream.php?channel=\(preferredChannel)")!
        return PreparedVideoStream(
            streamURL: fallbackURL,
            referer: resp.url.absoluteString,
            availableChannels: channels,
            selectedChannelName: "channel=\(preferredChannel)"
        )
    }

    // MARK: - Pure Parsers (Unit-Testable)

    public static func extractCID(from launchHTML: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"cid=([\w-]+,)"#) else { return nil }
        let range = NSRange(launchHTML.startIndex..<launchHTML.endIndex, in: launchHTML)
        guard let match = regex.firstMatch(in: launchHTML, range: range),
              let cidRange = Range(match.range(at: 1), in: launchHTML) else {
            return nil
        }
        return String(launchHTML[cidRange])
    }

    public static func parseSCORMTree(
        xml: String,
        basePostData: [String: String]
    ) throws -> [CourseMaterial] {
        let doc = try SwiftSoup.parse(xml, "", Parser.xmlParser())

        var resourceMap: [String: (base: String, href: String)] = [:]
        for res in try doc.select("resource").array() {
            let identifier = try res.attr("identifier")
            let base = try res.attr("xml:base")
            let href = try res.attr("href")
            if !identifier.isEmpty {
                resourceMap[identifier] = (base: base, href: href)
            }
        }

        var materials: [CourseMaterial] = []
        var counter = 0

        func traverse(element: Element, folderStack: [String]) throws {
            for child in element.children().array() {
                let tagName = child.tagName().lowercased()
                if tagName == "item" {
                    let title = extractItemTitle(from: child)
                    let identifierRef = try child.attr("identifierref")
                    if !identifierRef.isEmpty, let res = resourceMap[identifierRef] {
                        var postData = basePostData
                        postData["href"] = "\(res.base)@\(res.href)"
                        let cleanTitle = title.isEmpty ? "未命名教材_\(counter + 1)" : title
                        let folderPath = folderStack.joined(separator: " / ")
                        let inferredKind = inferKind(title: cleanTitle, href: res.href)

                        materials.append(
                            CourseMaterial(
                                id: "\(identifierRef)_\(counter)",
                                title: cleanTitle,
                                folderPath: folderPath,
                                postData: postData,
                                kind: inferredKind
                            )
                        )
                        counter += 1
                    }

                    let nextStack = title.isEmpty ? folderStack : (folderStack + [title])
                    try traverse(element: child, folderStack: nextStack)
                } else {
                    try traverse(element: child, folderStack: folderStack)
                }
            }
        }

        try traverse(element: doc, folderStack: [])
        return materials
    }

    private static func extractItemTitle(from item: Element) -> String {
        if let titleEl = item.children().array().first(where: { $0.tagName().lowercased() == "title" }),
           let text = try? titleEl.text() {
            let firstPart = text.split(separator: "\t").first.map(String.init) ?? text
            return firstPart.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let raw = item.ownText()
        let firstPart = raw.split(separator: "\t").first.map(String.init) ?? raw
        return firstPart.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func inferKind(title: String, href: String) -> MaterialKind {
        let lowerTitle = title.lowercased()
        let lowerHref = href.lowercased()
        if lowerTitle.contains("[錄]") || lowerTitle.contains("錄影") || lowerHref.contains("istream.ntut.edu.tw") {
            return .video
        }
        if lowerHref.hasSuffix(".pdf") || lowerTitle.hasSuffix(".pdf") {
            return .pdf
        }
        return .unknown
    }

    public enum FetchResourceParseOutcome: Equatable, Sendable {
        case resolved(ResolvedMaterialResult)
        case pdfPreviewPage(String)
        case failed
    }

    public static func parseFetchResourceResponse(
        statusCode: Int,
        body: String,
        locationHeader: String?
    ) -> FetchResourceParseOutcome {
        // Case 4: 302 redirect (e.g. download_preview -> download)
        if ((300...399).contains(statusCode) || body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
           let location = locationHeader, !location.isEmpty {
            var fullURL: String
            if location.hasPrefix("http://") || location.hasPrefix("https://") {
                fullURL = location
            } else if location.hasPrefix("/") {
                fullURL = "\(baseURL)\(location.dropFirst())"
            } else {
                fullURL = "\(baseURL)learn/path/\(location)"
            }
            fullURL = fullURL.replacingOccurrences(of: "download_preview", with: "download")
            return .resolved(ResolvedMaterialResult(url: fullURL, referer: fullURL, kind: .file))
        }

        guard statusCode == 200 else {
            return .failed
        }

        // Case 1: Full http(s) URL inside quotes
        if let fullURL = firstRegexGroup(pattern: #"["'](https?://[^"']+)["']"#, in: body) {
            let host = URL(string: fullURL)?.host?.lowercased() ?? ""
            let kind: MaterialKind
            if host.contains("istream.ntut.edu.tw") {
                kind = .video
            } else if host.contains("ntut.edu.tw") {
                kind = .file
            } else {
                kind = .externalLink
            }
            return .resolved(ResolvedMaterialResult(url: fullURL, referer: fullURL, kind: kind))
        }

        // Case 2: Root-relative path "/..."
        if let rootRelative = firstRegexGroup(pattern: #""(/[^"]+)""#, in: body) {
            let trimmed = rootRelative.hasPrefix("/") ? String(rootRelative.dropFirst()) : rootRelative
            let fullURL = "\(baseURL)\(trimmed)"
            return .resolved(ResolvedMaterialResult(url: fullURL, referer: fullURL, kind: .file))
        }

        // Case 3: Relative PDF preview page inside quotes
        if let relativePage = firstRegexGroup(pattern: #""([^"]+)""#, in: body) {
            let previewURL = "\(baseURL)learn/path/\(relativePage)"
            return .pdfPreviewPage(previewURL)
        }

        return .failed
    }

    public static func parsePDFPreviewURL(html: String) -> String? {
        guard let rel = firstRegexGroup(pattern: #"DEFAULT_URL.+['"]([^'"]+)['"]"#, in: html) else {
            return nil
        }
        if rel.hasPrefix("http://") || rel.hasPrefix("https://") {
            return rel
        }
        if rel.hasPrefix("/") {
            return "\(baseURL)\(rel.dropFirst())"
        }
        return "\(baseURL)learn/path/\(rel)"
    }

    public static func parseVideoChannels(html: String) -> [VideoChannelOption] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        var channels: [VideoChannelOption] = []

        if let playerNode = try? doc.getElementById("videoplayer") {
            for child in playerNode.children().array() {
                if let source = try? child.select("source").first(),
                   let src = try? source.attr("src"),
                   !src.isEmpty {
                    let name = child.id().isEmpty ? src : child.id()
                    channels.append(VideoChannelOption(name: name, src: src))
                }
            }
        }

        if channels.isEmpty, let allSources = try? doc.select("source[src]").array() {
            for (index, source) in allSources.enumerated() {
                if let src = try? source.attr("src"), !src.isEmpty {
                    let parentId = source.parent()?.id() ?? ""
                    let name = parentId.isEmpty ? "軌道 \(index + 1)" : parentId
                    channels.append(VideoChannelOption(name: name, src: src))
                }
            }
        }

        return channels
    }

    private static func firstRegexGroup(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2,
              let groupRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[groupRange])
    }
}
