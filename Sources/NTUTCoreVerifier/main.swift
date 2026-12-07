import Foundation
import NTUTCore

func assertEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ label: String) {
    guard lhs == rhs else {
        fputs("FAIL [\(label)]: expected \(rhs), got \(lhs)\n", stderr)
        exit(1)
    }
}

func assertTrue(_ condition: Bool, _ label: String) {
    guard condition else {
        fputs("FAIL [\(label)]\n", stderr)
        exit(1)
    }
}

func runUnitTests() throws {
    assertTrue(CookieFilter.isBlockedCookieName("BIGipServerVPFl/abc123"), "BIGipServer blocked")
    assertTrue(CookieFilter.isBlockedCookieName("bigipserver_pool"), "case-insensitive BIGipServer blocked")
    assertTrue(!CookieFilter.isBlockedCookieName("JSESSIONID"), "JSESSIONID allowed")
    assertTrue(!CookieFilter.isBlockedCookieName("PHPSESSID"), "PHPSESSID allowed")
    print("PASS: Cookie filtering")

    let semHTML = """
    <html><body><table>
        <tr><th>學期</th></tr>
        <tr><td><a href="Select.jsp?year=114&sem=2">114 學年度 第 2 學期</a></td></tr>
        <tr><td><a href="Select.jsp?year=114&sem=1">114 學年度 第 1 學期</a></td></tr>
    </table></body></html>
    """
    let semesters = try CourseService.parseSemesters(html: semHTML)
    assertEqual(semesters.count, 2, "semester count")
    assertEqual(semesters[0], Semester(year: "114", semester: "2"), "first semester")
    assertEqual(semesters[1].folderName, "114-1", "semester folder name")
    print("PASS: Semester parsing")

    let courseHTML = """
    <html><body>
    <table><tr><td>Header</td></tr></table>
    <table>
        <tr><td colspan="20">學號：111590001 姓名：王小明</td></tr>
        <tr><th>課號</th></tr>
        <tr>
            <td>３１２３４５</td>
            <td><a href="#">線性代數</a></td>
            <td>1</td><td>3.0</td><td>3</td><td>必修</td>
            <td><a href="#">林教授</a></td><td><a href="#">資工二甲</a></td>
            <td></td><td>2 3 4</td><td></td><td></td><td></td><td></td><td></td>
            <td><a href="#">科研423</a></td><td></td><td></td><td></td><td></td>
        </tr>
        <tr>
            <td>312999</td>
            <td><a href="#">已撤選課程</a></td>
            <td>1</td><td>2.0</td><td>2</td><td>選修</td>
            <td><a href="#">張老師</a></td><td><a href="#">資工二甲</a></td>
            <td></td><td></td><td>5 6</td><td></td><td></td><td></td><td></td>
            <td><a href="#">六教327</a></td><td>撤選</td><td></td><td></td><td></td>
        </tr>
        <tr><td colspan="20">總計</td></tr>
    </table>
    </body></html>
    """
    let courses = try CourseService.parseCourses(html: courseHTML)
    assertEqual(courses.count, 1, "active course count")
    assertEqual(courses[0].id, "312345", "full-width to half-width course id")
    assertEqual(courses[0].name, "線性代數", "course name")
    assertEqual(courses[0].schedule[.monday], ["2", "3", "4"], "monday periods")
    print("PASS: Course timetable parsing")

    let scormXML = """
    <manifest>
      <organizations><organization>
        <item identifier="DIR_1">
          <title>Week 01</title>
          <item identifier="ITEM_1" identifierref="RES_1"><title>Ch1_Slides.pdf\textra</title></item>
          <item identifier="ITEM_2" identifierref="RES_2"><title>[錄] 2026-03-01 上課錄影</title></item>
        </item>
      </organization></organizations>
      <resources>
        <resource identifier="RES_1" xml:base="/base/" href="ch1.pdf" />
        <resource identifier="RES_2" href="https://istream.ntut.edu.tw/videoplayer/index.php?id=99" />
      </resources>
    </manifest>
    """
    let materials = try IPlusService.parseSCORMTree(xml: scormXML, basePostData: ["course_id": "1001", "href": ""])
    assertEqual(materials.count, 2, "scorm material count")
    assertEqual(materials[0].folderPath, "Week 01", "folder path")
    assertEqual(materials[0].postData["href"], "/base/@ch1.pdf", "scorm href format")
    assertEqual(materials[1].kind, .video, "video kind inference")
    print("PASS: SCORM XML tree parsing")

    let videoOutcome = IPlusService.parseFetchResourceResponse(
        statusCode: 200,
        body: "<script>location.href='https://istream.ntut.edu.tw/videoplayer/player.php?v=123';</script>",
        locationHeader: nil
    )
    assertEqual(
        videoOutcome,
        .resolved(ResolvedMaterialResult(
            url: "https://istream.ntut.edu.tw/videoplayer/player.php?v=123",
            referer: "https://istream.ntut.edu.tw/videoplayer/player.php?v=123",
            kind: .video
        )),
        "istream video resolution"
    )
    print("PASS: SCORM resource URL resolution")

    let videoHTML = """
    <html><body><div id="videoplayer">
      <video id="camera"><source src="lectureStream.php?channel=1" type="video/mp4"></video>
      <video id="screen"><source src="lectureStream.php?channel=2" type="video/mp4"></video>
    </div></body></html>
    """
    let channels = IPlusService.parseVideoChannels(html: videoHTML)
    assertEqual(channels.count, 2, "video channel count")
    assertEqual(
        channels.first(where: { $0.channelNumber == "2" })?.fullURL?.absoluteString,
        "https://istream.ntut.edu.tw/videoplayer/lectureStream.php?channel=2",
        "channel=2 stream URL"
    )
    print("PASS: istream video channel parsing")
    print("\nALL UNIT VERIFICATION SUITES PASSED!")
}

func runLiveDiagnostics() async {
    let client = NTUTHTTPClient()
    let auth = NTUTAuthService(httpClient: client)
    let courseService = CourseService(httpClient: client, authService: auth)
    let iPlusService = IPlusService(httpClient: client, authService: auth)

    do {
        print("[1] Auto-login via Keychain...")
        guard let profile = try await auth.tryAutoLogin() else {
            print("No credentials stored in Keychain.")
            return
        }
        print("    OK: Logged in as \(profile.givenName) (\(profile.account))")

        print("[2] Checking sessionCheckApp.do...")
        let alive = await auth.checkSessionAlive()
        print("    sessionAlive = \(alive)")

        print("[3] Testing Course SSO step-by-step...")
        let nowMs = String(Int64(Date().timeIntervalSince1970 * 1000))
        let ssoResp = try await client.get(
            "\(NTUTAuthService.portalHost)ssoIndex.do",
            query: [
                "apUrl": "https://aps.ntut.edu.tw/course/tw/courseSID.jsp",
                "apOu": "aa_0010-oauth",
                "sso": "true",
                "datetime1": nowMs
            ]
        )
        print("    ssoIndex status=\(ssoResp.statusCode) finalURL=\(ssoResp.url.absoluteString)")
        let ssoHTML = ssoResp.string()
        print("    ssoIndex snippet: \(ssoHTML.prefix(300).replacingOccurrences(of: "\n", with: " "))")

        print("[4] Calling courseService.fetchSemesters...")
        let semesters = try await courseService.fetchSemesters(studentId: profile.account)
        print("    Found \(semesters.count) semesters: \(semesters.prefix(3).map(\.displayName))")

        if let targetSem = semesters.dropFirst().first ?? semesters.first {
            print("[5] Fetching courses for \(targetSem.displayName)...")
            let courses = try await courseService.fetchCourses(studentId: profile.account, semester: targetSem)
            print("    Found \(courses.count) courses: \(courses.map { "\($0.id) \($0.name)" })")

            for course in courses.prefix(4) {
                print("[6] Fetching i-Plus materials for \(course.id) \(course.name)...")
                do {
                    let mats = try await iPlusService.fetchMaterials(courseId: course.id)
                    print("    Found \(mats.count) materials (sample: \(mats.prefix(3).map(\.title)))")
                    if let firstFile = mats.first(where: { $0.kind != .video }) {
                        let resolved = try await iPlusService.resolveMaterial(firstFile, courseId: course.id)
                        print("    Sample file resolved: [\(resolved.kind.rawValue)] \(resolved.url)")
                    }
                    if let videoMat = mats.first(where: { $0.kind == .video }) {
                        let resolved = try await iPlusService.resolveMaterial(videoMat, courseId: course.id)
                        print("    Video page resolved: \(resolved.url)")
                        let prepared = try await iPlusService.prepareVideoStream(videoPageURL: resolved.url, preferredChannel: "2")
                        print("    Video stream URL: \(prepared.streamURL.absoluteString) (channels: \(prepared.availableChannels.map(\.src)))")
                        break
                    }
                } catch {
                    print("    i-Plus note for \(course.id): \(error.localizedDescription)")
                }
            }
        }
    } catch {
        print("LIVE ERROR: \(error)")
        print("Localized: \(error.localizedDescription)")
    }
}

if CommandLine.arguments.contains("--live") {
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        await runLiveDiagnostics()
        semaphore.signal()
    }
    semaphore.wait()
} else {
    do {
        try runUnitTests()
    } catch {
        fputs("UNEXPECTED ERROR: \(error)\n", stderr)
        exit(1)
    }
}
