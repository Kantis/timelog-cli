import Foundation

/// 90 → "1:30"
public func hmm(_ minutes: Int) -> String {
    String(format: "%d:%02d", minutes / 60, minutes % 60)
}

public func render(codes: [Code]) -> String {
    codes.map { c in
        var line = "\(c.favourite ? "*" : " ") \(c.code)  \(c.name)"
        if !c.parent.isEmpty { line += "  [\(c.parent)]" }
        if !c.project.isEmpty { line += "  — \(c.project)" }
        if c.commentRequired { line += "  (comment required)" }
        return line
    }.joined(separator: "\n")
}

private func entryLine(code: String, minutes: Int, name: String, comment: String) -> String {
    let time = hmm(minutes)
    var line = "  \(code)  \(String(repeating: " ", count: max(0, 5 - time.count)))\(time)  \(name)"
    if !comment.isEmpty { line += " — \(comment)" }
    return line
}

public func render(day: Day, status: String, entries: [Entry]) -> String {
    let total = entries.reduce(0) { $0 + $1.minutes }
    var lines = ["\(day)  \(status)  total \(hmm(total))"]
    if entries.isEmpty { lines.append("  (no entries)") }
    lines += entries.map { entryLine(code: $0.code, minutes: $0.minutes, name: $0.taskName, comment: $0.comment) }
    return lines.joined(separator: "\n")
}

/// `codes` is used to show code numbers and names for the entries to add.
public func render(plan: ReplacePlan, codes: [Code]) -> String {
    let byTask = Dictionary(codes.map { ($0.taskId, $0) }, uniquingKeysWith: { a, _ in a })
    var lines = ["Replace \(plan.day):", "Remove:"]
    if plan.remove.isEmpty { lines.append("  (nothing)") }
    lines += plan.remove.map { entryLine(code: $0.code, minutes: $0.minutes, name: $0.taskName, comment: $0.comment) }
    lines.append("Add:")
    if plan.add.isEmpty { lines.append("  (nothing — the day will be empty)") }
    lines += plan.add.map {
        let c = byTask[$0.taskID]
        return entryLine(code: c?.code ?? "#\($0.taskID)", minutes: $0.minutes, name: c?.name ?? "", comment: $0.comment)
    }
    lines.append("Total: \(hmm(plan.minutesBefore)) → \(hmm(plan.minutesAfter))")
    return lines.joined(separator: "\n")
}
