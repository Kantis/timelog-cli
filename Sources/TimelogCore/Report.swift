import Foundation

/// A complete day of time registrations, as produced by the reporting skill.
public struct Report: Decodable, Sendable {
    public let date: String
    public let entries: [ReportEntry]
    public init(date: String, entries: [ReportEntry]) {
        self.date = date
        self.entries = entries
    }
}

public struct ReportEntry: Decodable, Sendable {
    public let code: String
    public let minutes: Int
    public let comment: String?
    public init(code: String, minutes: Int, comment: String?) {
        self.code = code
        self.minutes = minutes
        self.comment = comment
    }
}

public struct ResolvedEntry: Equatable, Sendable {
    public let code: Code
    public let minutes: Int
    public let comment: String
}

public struct ValidationErrors: Error, CustomStringConvertible {
    public let problems: [String]
    public var description: String { "invalid report:\n" + problems.map { "  - \($0)" }.joined(separator: "\n") }
}

/// Checks the whole report and collects every problem, so the caller can fix them in one go.
public func validate(_ report: Report, codes: [Code]) -> Result<(Day, [ResolvedEntry]), ValidationErrors> {
    var problems: [String] = []
    let day = Day(report.date)
    if day == nil { problems.append("date '\(report.date)' is not a valid YYYY-MM-DD date") }

    let byCode = Dictionary(codes.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    var resolved: [ResolvedEntry] = []
    for (i, e) in report.entries.enumerated() {
        let label = "entry \(i + 1)"
        let codeString = e.code.trimmingCharacters(in: .whitespacesAndNewlines)
        let comment = (e.comment ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code = byCode[codeString] else {
            problems.append("\(label): unknown code '\(codeString)' — see `timelog codes`")
            continue
        }
        var ok = true
        if e.minutes <= 0 {
            problems.append("\(label): minutes must be greater than 0 (got \(e.minutes))")
            ok = false
        }
        if code.commentRequired && comment.isEmpty {
            problems.append("\(label): code \(code.code) requires a comment")
            ok = false
        }
        if ok { resolved.append(ResolvedEntry(code: code, minutes: e.minutes, comment: comment)) }
    }

    if let day, problems.isEmpty { return .success((day, resolved)) }
    return .failure(ValidationErrors(problems: problems))
}
