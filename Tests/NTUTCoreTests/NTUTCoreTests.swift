import Foundation
import Testing
@testable import NTUTCore

@Suite("NTUTCore Parsing and Storage Tests")
struct NTUTCoreTests {

    @Test("Filters malformed BIGipServer cookies")
    func blocksMalformedBIGipServerCookies() {
        #expect(CookieFilter.isBlockedCookieName("BIGipServerVPFl/abc123"))
        #expect(CookieFilter.isBlockedCookieName("bigipserver_pool"))
        #expect(!CookieFilter.isBlockedCookieName("JSESSIONID"))
        #expect(!CookieFilter.isBlockedCookieName("PHPSESSID"))
    }

    @Test("Parses semester list from Select.jsp HTML")
    func parseSemestersFromSelectJSP() throws {
        let html = """
        <html><body>
        <table>
            <tr><th>學期</th></tr>
            <tr><td><a href="Select.jsp?year=114&sem=2">114 學年度 第 2 學期</a></td></tr>
            <tr><td><a href="Select.jsp?year=114&sem=1">114 學年度 第 1 學期</a></td></tr>
            <tr><td><a href="Select.jsp?year=113&sem=2">113 學年度 第 2 學期</a></td></tr>
        </table>
        </body></html>
        """

        let semesters = try CourseService.parseSemesters(html: html)
        #expect(semesters.count == 3)
        #expect(semesters[0] == Semester(year: "114", semester: "2"))
        #expect(semesters[1] == Semester(year: "114", semester: "1"))
        #expect(semesters[2].folderName == "113-2")
    }

    @Test("Parses courses, filters withdrawn, extracts weekly schedule")
    func parseCoursesFiltersWithdrawnAndExtractsSchedule() throws {
        let html = """
        <html><body>
        <table><tr><td>Header</td></tr></table>
        <table>
            <tr><td colspan="20">學號：111590001 姓名：王小明</td></tr>
            <tr><th>課號</th></tr>
            <tr>
                <td>３１２３４５</td>
                <td><a href="#">線性代數</a></td>
                <td>1</td>
                <td>3.0</td>
                <td>3</td>
                <td>必修</td>
                <td><a href="#">林教授</a></td>
                <td><a href="#">資工二甲</a></td>
                <td></td>
                <td>2 3 4</td>
                <td></td>
                <td></td>
                <td></td>
                <td></td>
                <td></td>
                <td><a href="#">科研423</a></td>
                <td></td>
                <td></td>
                <td></td>
                <td></td>
            </tr>
            <tr>
                <td>312999</td>
                <td><a href="#">已撤選課程</a></td>
                <td>1</td>
                <td>2.0</td>
                <td>2</td>
                <td>選修</td>
                <td><a href="#">張老師</a></td>
                <td><a href="#">資工二甲</a></td>
                <td></td>
                <td></td>
                <td>5 6</td>
                <td></td>
                <td></td>
                <td></td>
                <td></td>
                <td><a href="#">六教327</a></td>
                <td>撤選</td>
                <td></td>
                <td></td>
                <td></td>
            </tr>
            <tr><td colspan="20">總計</td></tr>
        </table>
        </body></html>
        """

        let courses = try CourseService.parseCourses(html: html)
        #expect(courses.count == 1)
        let course = courses[0]
        #expect(course.id == "312345")
        #expect(course.name == "線性代數")
        #expect(course.teachers == ["林教授"])
        #expect(course.classrooms == ["科研423"])
        #expect(course.schedule[.monday] == ["2", "3", "4"])
    }

    @Test("Parses SCORM XML tree preserving folder path and video kind")
    func parseSCORMTreePreservesFolderAndVideoKind() throws {
        let xml = """
        <manifest>
          <organizations>
            <organization>
              <item identifier="DIR_1">
                <title>Week 01</title>
                <item identifier="ITEM_1" identifierref="RES_1">
                  <title>Ch1_Slides.pdf\textra</title>
                </item>
                <item identifier="ITEM_2" identifierref="RES_2">
                  <title>[錄] 2026-03-01 上課錄影</title>
                </item>
              </item>
            </organization>
          </organizations>
          <resources>
            <resource identifier="RES_1" xml:base="/base/" href="ch1.pdf" />
            <resource identifier="RES_2" href="https://istream.ntut.edu.tw/videoplayer/index.php?id=99" />
          </resources>
        </manifest>
        """

        let basePost = ["course_id": "1001", "read_key": "abc", "href": ""]
        let materials = try IPlusService.parseSCORMTree(xml: xml, basePostData: basePost)
        #expect(materials.count == 2)

        #expect(materials[0].title == "Ch1_Slides.pdf")
        #expect(materials[0].folderPath == "Week 01")
        #expect(materials[0].kind == .pdf)
        #expect(materials[0].postData["href"] == "/base/@ch1.pdf")

        #expect(materials[1].title == "[錄] 2026-03-01 上課錄影")
        #expect(materials[1].folderPath == "Week 01")
        #expect(materials[1].kind == .video)
    }

    @Test("Resolves all 4 SCORM_fetchResource.php response formats")
    func parseFetchResourceResponseAllFourCases() {
        let videoOutcome = IPlusService.parseFetchResourceResponse(
            statusCode: 200,
            body: "<script>location.href='https://istream.ntut.edu.tw/videoplayer/player.php?v=123';</script>",
            locationHeader: nil
        )
        #expect(
            videoOutcome == .resolved(
                ResolvedMaterialResult(
                    url: "https://istream.ntut.edu.tw/videoplayer/player.php?v=123",
                    referer: "https://istream.ntut.edu.tw/videoplayer/player.php?v=123",
                    kind: .video
                )
            )
        )

        let relOutcome = IPlusService.parseFetchResourceResponse(
            statusCode: 200,
            body: "window.location=\"/base/10001/course/doc.zip\";",
            locationHeader: nil
        )
        #expect(
            relOutcome == .resolved(
                ResolvedMaterialResult(
                    url: "https://istudy.ntut.edu.tw/base/10001/course/doc.zip",
                    referer: "https://istudy.ntut.edu.tw/base/10001/course/doc.zip",
                    kind: .file
                )
            )
        )

        let pdfOutcome = IPlusService.parseFetchResourceResponse(
            statusCode: 200,
            body: "window.location=\"viewpdf.php?id=55\";",
            locationHeader: nil
        )
        #expect(pdfOutcome == .pdfPreviewPage("https://istudy.ntut.edu.tw/learn/path/viewpdf.php?id=55"))
        let pdfReal = IPlusService.parsePDFPreviewURL(html: "var DEFAULT_URL = 'getpdf.php?f=abc.pdf';")
        #expect(pdfReal == "https://istudy.ntut.edu.tw/learn/path/getpdf.php?f=abc.pdf")

        let redirectOutcome = IPlusService.parseFetchResourceResponse(
            statusCode: 302,
            body: "",
            locationHeader: "download_preview.php?path=hw1.docx"
        )
        #expect(
            redirectOutcome == .resolved(
                ResolvedMaterialResult(
                    url: "https://istudy.ntut.edu.tw/learn/path/download.php?path=hw1.docx",
                    referer: "https://istudy.ntut.edu.tw/learn/path/download.php?path=hw1.docx",
                    kind: .file
                )
            )
        )
    }

    @Test("Parses istream video player channels and resolves channel=2")
    func parseVideoChannelsDefaultsToChannel2() {
        let html = """
        <html><body>
        <div id="videoplayer">
            <video id="camera"><source src="lectureStream.php?channel=1" type="video/mp4"></video>
            <video id="screen"><source src="lectureStream.php?channel=2" type="video/mp4"></video>
        </div>
        </body></html>
        """

        let channels = IPlusService.parseVideoChannels(html: html)
        #expect(channels.count == 2)
        let ch2 = channels.first { $0.channelNumber == "2" }
        #expect(ch2?.fullURL?.absoluteString == "https://istream.ntut.edu.tw/videoplayer/lectureStream.php?channel=2")
    }

    @Test("Sanitizes folder/file paths and detects already downloaded files")
    func filePathSanitizationAndSkipExisting() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ntut_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let semester = Semester(year: "114", semester: "2")
        let courseDir = FilePathHelper.courseDirectory(
            rootDirectory: tempRoot,
            semester: semester,
            courseName: "作業系統 / OS:Lab"
        )
        #expect(courseDir.path.hasSuffix("114-2/作業系統 _ OS_Lab"))

        try FileManager.default.createDirectory(at: courseDir, withIntermediateDirectories: true)
        let videoFile = courseDir.appendingPathComponent("[錄] 第一週.mp4")
        try Data("fake-mp4-bytes".utf8).write(to: videoFile)

        let found = FilePathHelper.existingDownloadedFile(
            in: courseDir,
            materialTitle: "[錄] 第一週",
            kind: .video
        )
        #expect(found?.lastPathComponent == "[錄] 第一週.mp4")
    }
}
