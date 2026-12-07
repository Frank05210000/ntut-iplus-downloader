import Foundation
import SwiftSoup

public enum CourseServiceError: Error, LocalizedError {
    case ssoLoginFailed
    case parseFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ssoLoginFailed:
            return "課程系統（aps.ntut.edu.tw）SSO 登入失敗"
        case .parseFailed(let detail):
            return "無法解析課表資料：\(detail)"
        }
    }
}

public actor CourseService {
    private static let ssoLoginURL = "\(NTUTAuthService.portalHost)ssoIndex.do"
    private static let courseCNHost = "https://aps.ntut.edu.tw/course/tw/"
    private static let selectURL = "\(courseCNHost)Select.jsp"

    private let httpClient: NTUTHTTPClient
    private let authService: NTUTAuthService
    private var isLoggedIn = false

    public init(httpClient: NTUTHTTPClient, authService: NTUTAuthService) {
        self.httpClient = httpClient
        self.authService = authService
    }

    public func resetSession() {
        isLoggedIn = false
    }

    public func ensureCourseSession() async throws {
        let reloggedIn = try await authService.ensurePortalSession()
        if reloggedIn {
            isLoggedIn = false
        }
        guard !isLoggedIn else { return }

        let nowMs = String(Int64(Date().timeIntervalSince1970 * 1000))
        let ssoResp = try await httpClient.get(
            Self.ssoLoginURL,
            query: [
                "apUrl": "https://aps.ntut.edu.tw/course/tw/courseSID.jsp",
                "apOu": "aa_0010-oauth",
                "sso": "true",
                "datetime1": nowMs
            ]
        )

        let doc = try SwiftSoup.parse(ssoResp.string())
        guard let form = try doc.select("form").first() else {
            throw CourseServiceError.ssoLoginFailed
        }
        let action = try form.attr("action")
        var formData: [String: String] = [:]
        for input in try doc.select("input").array() {
            let name = try input.attr("name")
            let value = try input.attr("value")
            if !name.isEmpty {
                formData[name] = value
            }
        }

        let jumpURL = action.hasPrefix("http") ? action : "\(NTUTAuthService.portalHost)\(action)"
        let postResp = try await httpClient.postForm(jumpURL, form: formData)

        // If oauth2Server returned an intermediate HTML page with a redirect link (instead of 302),
        // resolve it relative to postResp.url and follow it.
        if postResp.url.host?.lowercased() != "aps.ntut.edu.tw" {
            let postDoc = try SwiftSoup.parse(postResp.string())
            if let linkHref = try postDoc.select("a").first()?.attr("href"),
               !linkHref.isEmpty,
               let resolved = URL(string: linkHref, relativeTo: postResp.url)?.absoluteString {
                _ = try await httpClient.get(resolved)
            }
        }

        isLoggedIn = true
    }

    public func fetchSemesters(studentId: String) async throws -> [Semester] {
        try await ensureCourseSession()
        let resp = try await httpClient.postForm(
            Self.selectURL,
            form: [
                "code": studentId,
                "format": "-3"
            ]
        )
        let semesters = try Self.parseSemesters(html: resp.string())
        if semesters.isEmpty {
            // Session might have expired on aps.ntut.edu.tw; retry once after fresh SSO
            isLoggedIn = false
            try await ensureCourseSession()
            let retryResp = try await httpClient.postForm(
                Self.selectURL,
                form: ["code": studentId, "format": "-3"]
            )
            return try Self.parseSemesters(html: retryResp.string())
        }
        return semesters
    }

    public func fetchCourses(studentId: String, semester: Semester) async throws -> [Course] {
        try await ensureCourseSession()
        let resp = try await httpClient.postForm(
            Self.selectURL,
            form: [
                "code": studentId,
                "format": "-2",
                "year": semester.year,
                "sem": semester.semester
            ]
        )
        return try Self.parseCourses(html: resp.string())
    }

    // MARK: - Pure HTML Parsers (Unit-Testable)

    public static func parseSemesters(html: String) throws -> [Semester] {
        let doc = try SwiftSoup.parse(html)
        guard let table = try doc.select("table").first() else {
            return []
        }
        let rows = try table.select("tr").array()
        var result: [Semester] = []
        let regex = try NSRegularExpression(pattern: #"(\d+)\s*學年度\s*第\s*(\d+)"#)

        for row in rows.dropFirst() {
            guard let linkText = try row.select("a").first()?.text() else { continue }
            let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if let match = regex.firstMatch(in: trimmed, range: range),
               let yearRange = Range(match.range(at: 1), in: trimmed),
               let semRange = Range(match.range(at: 2), in: trimmed) {
                result.append(Semester(year: String(trimmed[yearRange]), semester: String(trimmed[semRange])))
            } else {
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if parts.count >= 3 {
                    result.append(Semester(year: parts[0], semester: parts[2]))
                }
            }
        }
        return result
    }

    public static func parseCourses(html: String) throws -> [Course] {
        let doc = try SwiftSoup.parse(html)
        let tables = try doc.select("table").array()
        guard tables.count >= 2 else {
            return []
        }

        let rows = try tables[1].select("tr").array()
        guard rows.count > 3 else {
            return []
        }

        let dayOrder: [Weekday] = [
            .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday
        ]
        var courses: [Course] = []

        for row in rows.dropFirst(2).dropLast(1) {
            let cells = try row.select("td").array()
            guard cells.count >= 17 else { continue }

            let statusText = try cells[16].text()
            if statusText.contains("撤選") {
                continue
            }

            let rawId = try cells[0].text()
            let courseId = fullWidthToHalfWidth(rawId)
                .replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
            guard !courseId.isEmpty else { continue }

            let name: String
            if let firstLink = try cells[1].select("a").first() {
                name = try firstLink.text().trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                name = try cells[1].text().trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let credits = try cells[3].text().trimmingCharacters(in: .whitespacesAndNewlines)
            let hours = try cells[4].text().trimmingCharacters(in: .whitespacesAndNewlines)

            let teachers = try cells[6].select("a").array()
                .map { try $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let classrooms = try cells[15].select("a").array()
                .map { try $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            var schedule: [Weekday: [String]] = [:]
            for dayIndex in 0..<7 {
                let rawPeriods = fullWidthToHalfWidth(try cells[dayIndex + 8].text())
                let periods = rawPeriods
                    .split(whereSeparator: { $0.isWhitespace })
                    .map(String.init)
                    .filter { !$0.isEmpty }
                if !periods.isEmpty {
                    schedule[dayOrder[dayIndex]] = periods
                }
            }

            courses.append(
                Course(
                    id: courseId,
                    name: name,
                    credits: credits,
                    hours: hours,
                    teachers: teachers,
                    classrooms: classrooms,
                    schedule: schedule
                )
            )
        }

        return courses
    }

    public static func fullWidthToHalfWidth(_ input: String) -> String {
        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(input.unicodeScalars.count)
        for scalar in input.unicodeScalars {
            if scalar.value == 12288 {
                scalars.append(UnicodeScalar(32)!)
            } else if scalar.value > 65280 && scalar.value < 65375,
                      let half = UnicodeScalar(scalar.value - 65248) {
                scalars.append(half)
            } else {
                scalars.append(scalar)
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }
}
