import Foundation

/// A calendar date in `YYYY-MM-DD` form, validated against the Gregorian calendar.
public struct Day: Hashable, Comparable, CustomStringConvertible, Sendable {
    public let string: String

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()

    public init?(_ s: String) {
        guard s.count == 10,
              let date = Day.formatter.date(from: s),
              Day.formatter.string(from: date) == s
        else { return nil }
        string = s
    }

    public static func today() -> Day {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return Day(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))!
    }

    /// Format TimeLog expects for date fields; no timezone conversion.
    public var apiDateTime: String { "\(string)T00:00:00" }
    public var description: String { string }
    public static func < (a: Day, b: Day) -> Bool { a.string < b.string }
}

public struct User: Equatable, Sendable {
    public let userID: Int
    public let firstName: String
    public init(userID: Int, firstName: String) {
        self.userID = userID
        self.firstName = firstName
    }
}

/// A task you can report time on. `code` is TimeLog's human-readable task number (`TaskNo`).
public struct Code: Equatable, Codable, Sendable {
    public let taskId: Int
    public let code: String
    public let name: String
    public let parent: String
    public let projectId: Int
    public let commentRequired: Bool
    public let favourite: Bool
    /// Project name; many codes share a task name across projects.
    public let project: String
    public init(taskId: Int, code: String, name: String, parent: String,
                projectId: Int, commentRequired: Bool, favourite: Bool, project: String = "") {
        self.taskId = taskId
        self.code = code
        self.name = name
        self.parent = parent
        self.projectId = projectId
        self.commentRequired = commentRequired
        self.favourite = favourite
        self.project = project
    }
}

/// An existing time registration on a day.
public struct Entry: Equatable, Sendable {
    public let registrationID: Int
    public let taskID: Int
    public let code: String
    public let taskName: String
    public let projectName: String
    public let minutes: Int
    public let comment: String
    public init(registrationID: Int, taskID: Int, code: String, taskName: String,
                projectName: String, minutes: Int, comment: String) {
        self.registrationID = registrationID
        self.taskID = taskID
        self.code = code
        self.taskName = taskName
        self.projectName = projectName
        self.minutes = minutes
        self.comment = comment
    }
}

/// A registration to create. `id` is generated client-side; TimeLog requires it.
public struct NewRegistration: Equatable, Sendable {
    public let id: UUID
    public let taskID: Int
    public let userID: Int
    public let day: Day
    public let minutes: Int
    public let comment: String
    public init(id: UUID, taskID: Int, userID: Int, day: Day, minutes: Int, comment: String) {
        self.id = id
        self.taskID = taskID
        self.userID = userID
        self.day = day
        self.minutes = minutes
        self.comment = comment
    }
}

public enum TimelogError: Error, CustomStringConvertible, Equatable {
    case config(String)
    case http(status: Int, message: String)
    case notJSON(url: String)
    case refused(String)
    case partial(String)

    public var description: String {
        switch self {
        case .config(let m): return m
        case .http(let status, let message): return "TimeLog API returned HTTP \(status): \(message)"
        case .notJSON(let url):
            return "expected JSON from \(url) but got something else — check TIMELOG_BASE_URL (should look like https://app8.timelog.com/<account>/api/v1)"
        case .refused(let m): return m
        case .partial(let m): return m
        }
    }
}
