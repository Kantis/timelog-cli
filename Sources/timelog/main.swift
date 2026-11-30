import Foundation
import TimelogCore

let usage = """
usage:
  timelog whoami                                   show user and API base URL
  timelog codes [--json]                           list codes you can report on
  timelog day [YYYY-MM-DD] [--json]                show a day's entries (default: today)
  timelog replace REPORT.json [--dry-run] [--yes]  replace a whole day with a report

environment:
  TIMELOG_BASE_URL  default \(Config.defaultBaseURL)
  TIMELOG_PAT_FILE  default ~/.timelog-pat
"""

func eprint(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

func usageError(_ message: String) -> Never {
    eprint("error: \(message)\n\n\(usage)")
    exit(2)
}

func printJSON(_ value: Any) throws {
    let data = try JSONSerialization.data(withJSONObject: value,
                                          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    print(String(decoding: data, as: UTF8.self))
}

func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}

/// Splits arguments into flags (checked against `allowed`) and positionals.
func parse(_ args: [String], allowed: Set<String>, maxPositionals: Int) -> (flags: Set<String>, positionals: [String]) {
    var flags = Set<String>(), positionals: [String] = []
    for a in args {
        if a.hasPrefix("-") {
            guard allowed.contains(a) else { usageError("unknown option '\(a)'") }
            flags.insert(a)
        } else {
            positionals.append(a)
        }
    }
    if positionals.count > maxPositionals { usageError("too many arguments") }
    return (flags, positionals)
}

func dayJSON(_ day: Day, _ status: String, _ entries: [Entry]) -> [String: Any] {
    ["date": day.string, "status": status, "entries": entries.map {
        ["registrationId": $0.registrationID, "code": $0.code, "taskName": $0.taskName,
         "projectName": $0.projectName, "minutes": $0.minutes, "comment": $0.comment] as [String: Any]
    }]
}

func showDay(_ api: TimelogAPI, _ day: Day, json: Bool) async throws {
    let user = try await api.currentUser()
    async let status = api.approvalStatus(userID: user.userID, day: day)
    async let entries = api.entries(on: day)
    let (s, e) = try await (status, entries)
    if json { try printJSON(dayJSON(day, s, e)) } else { print(render(day: day, status: s, entries: e)) }
}

func confirm(_ prompt: String) -> Bool {
    print(prompt, terminator: "")
    fflush(stdout)
    let answer = (readLine() ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    return answer == "y" || answer == "yes"
}

func run(_ args: [String]) async throws {
    guard let command = args.first else { usageError("missing command") }
    let rest = Array(args.dropFirst())
    if command == "-h" || command == "--help" || command == "help" { print(usage); return }

    switch command {
    case "whoami":
        _ = parse(rest, allowed: [], maxPositionals: 0)
        let config = try Config.load()
        let user = try await HTTPTimelogAPI(config: config).currentUser()
        print("\(user.firstName) (user \(user.userID)) at \(config.baseURL.absoluteString)")

    case "codes":
        let (flags, _) = parse(rest, allowed: ["--json"], maxPositionals: 0)
        let codes = try await fetchAllCodes(HTTPTimelogAPI(config: Config.load()))
        if flags.contains("--json") { try printJSON(codes) } else { print(render(codes: codes)) }

    case "day":
        let (flags, positionals) = parse(rest, allowed: ["--json"], maxPositionals: 1)
        var day = Day.today()
        if let s = positionals.first {
            guard let d = Day(s) else { usageError("'\(s)' is not a valid YYYY-MM-DD date") }
            day = d
        }
        try await showDay(HTTPTimelogAPI(config: Config.load()), day, json: flags.contains("--json"))

    case "replace":
        let (flags, positionals) = parse(rest, allowed: ["--dry-run", "--yes"], maxPositionals: 1)
        guard let path = positionals.first else { usageError("replace needs a report file") }
        let report: Report
        do {
            report = try JSONDecoder().decode(Report.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        } catch {
            throw TimelogError.config("cannot read report \(path): \(error)")
        }
        let api = HTTPTimelogAPI(config: try Config.load())
        let codes = try await fetchAllCodes(api)
        let (day, entries) = try validate(report, codes: codes).get()
        let plan = try await makePlan(api: api, day: day, entries: entries)
        print(render(plan: plan, codes: codes))
        if flags.contains("--dry-run") { return }
        if !flags.contains("--yes") {
            guard isatty(0) != 0 else {
                throw TimelogError.refused("refusing to replace without --yes when stdin is not a terminal")
            }
            guard confirm("Replace \(day)? [y/N] ") else { print("Aborted; nothing changed."); return }
        }
        try await execute(plan, api: api)
        print("")
        try await showDay(api, day, json: false)

    default:
        usageError("unknown command '\(command)'")
    }
}

do {
    try await run(Array(CommandLine.arguments.dropFirst()))
} catch {
    eprint("error: \(error)")
    exit(1)
}
