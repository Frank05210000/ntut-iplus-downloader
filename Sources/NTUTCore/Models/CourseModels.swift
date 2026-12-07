import Foundation

public struct UserProfile: Codable, Equatable, Sendable {
    public let account: String
    public let givenName: String
    public let email: String

    public init(account: String, givenName: String, email: String = "") {
        self.account = account
        self.givenName = givenName
        self.email = email
    }
}

public struct Semester: Codable, Hashable, Identifiable, Sendable {
    public let year: String
    public let semester: String

    public var id: String { "\(year)-\(semester)" }

    public var displayName: String {
        "\(year) 學年度 第 \(semester) 學期"
    }

    public var folderName: String {
        "\(year)-\(semester)"
    }

    public init(year: String, semester: String) {
        self.year = year.trimmingCharacters(in: .whitespacesAndNewlines)
        self.semester = semester.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum Weekday: Int, CaseIterable, Codable, Hashable, Sendable {
    case sunday = 0
    case monday = 1
    case tuesday = 2
    case wednesday = 3
    case thursday = 4
    case friday = 5
    case saturday = 6

    public var shortLabel: String {
        switch self {
        case .sunday: return "週日"
        case .monday: return "週一"
        case .tuesday: return "週二"
        case .wednesday: return "週三"
        case .thursday: return "週四"
        case .friday: return "週五"
        case .saturday: return "週六"
        }
    }

    public static let weekdaysOrder: [Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]
}

public struct Course: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let credits: String
    public let hours: String
    public let teachers: [String]
    public let classrooms: [String]
    public let schedule: [Weekday: [String]]

    public var teacherSummary: String {
        teachers.joined(separator: "、")
    }

    public var classroomSummary: String {
        classrooms.joined(separator: "、")
    }

    public init(
        id: String,
        name: String,
        credits: String = "",
        hours: String = "",
        teachers: [String] = [],
        classrooms: [String] = [],
        schedule: [Weekday: [String]] = [:]
    ) {
        self.id = id
        self.name = name
        self.credits = credits
        self.hours = hours
        self.teachers = teachers
        self.classrooms = classrooms
        self.schedule = schedule
    }
}

public enum MaterialKind: String, Codable, Hashable, Sendable {
    case unknown
    case file
    case pdf
    case video
    case externalLink

    public var label: String {
        switch self {
        case .unknown: return "教材"
        case .file: return "檔案"
        case .pdf: return "PDF"
        case .video: return "上課錄影"
        case .externalLink: return "外部連結"
        }
    }
}

public struct VideoChannelOption: Codable, Hashable, Identifiable, Sendable {
    public var id: String { src }
    public let name: String
    public let src: String

    public var fullURL: URL? {
        if src.lowercased().hasPrefix("http://") || src.lowercased().hasPrefix("https://") {
            return URL(string: src)
        }
        let trimmed = src.hasPrefix("/") ? String(src.dropFirst()) : src
        return URL(string: "https://istream.ntut.edu.tw/videoplayer/\(trimmed)")
    }

    public var channelNumber: String? {
        guard let url = fullURL,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let item = components.queryItems?.first(where: { $0.name.lowercased() == "channel" }) else {
            return nil
        }
        return item.value
    }

    public init(name: String, src: String) {
        self.name = name
        self.src = src
    }
}

public struct CourseMaterial: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let folderPath: String
    public let postData: [String: String]
    public var kind: MaterialKind
    public var resolvedURL: String?
    public var referer: String?

    public init(
        id: String,
        title: String,
        folderPath: String = "",
        postData: [String: String],
        kind: MaterialKind = .unknown,
        resolvedURL: String? = nil,
        referer: String? = nil
    ) {
        self.id = id
        self.title = title
        self.folderPath = folderPath
        self.postData = postData
        self.kind = kind
        self.resolvedURL = resolvedURL
        self.referer = referer
    }
}

public struct ResolvedMaterialResult: Equatable, Sendable {
    public let url: String
    public let referer: String
    public let kind: MaterialKind

    public init(url: String, referer: String, kind: MaterialKind) {
        self.url = url
        self.referer = referer
        self.kind = kind
    }
}
