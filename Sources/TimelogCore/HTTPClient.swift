import Foundation

public struct Config: Sendable {
    public static let defaultBaseURL = "https://app8.timelog.com/fortnox_new/api/v1"

    public let baseURL: URL
    public let token: String

    public init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }

    /// Base URL from `TIMELOG_BASE_URL` (default: Fortnox's account), token from the file in
    /// `TIMELOG_PAT_FILE` (default: `~/.timelog-pat`).
    public static func load(env: [String: String] = ProcessInfo.processInfo.environment,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> Config {
        let base = env["TIMELOG_BASE_URL"] ?? defaultBaseURL
        guard let url = URL(string: base), url.scheme == "https", url.host != nil else {
            throw TimelogError.config("TIMELOG_BASE_URL '\(base)' is not an https URL")
        }
        let path = env["TIMELOG_PAT_FILE"] ?? home.appendingPathComponent(".timelog-pat").path
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else {
            throw TimelogError.config("cannot read TimeLog token file \(path) — create a personal access token at https://login.timelog.com/personaltoken and save it there")
        }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw TimelogError.config("TimeLog token file \(path) is empty") }
        return Config(baseURL: url, token: token)
    }
}

// MARK: - Requests

public enum Requests {
    private static func request(_ c: Config, _ path: String, query: [(String, String)] = [],
                                method: String = "GET") -> URLRequest {
        var components = URLComponents(url: c.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var r = URLRequest(url: components.url!)
        r.httpMethod = method
        r.setValue("Bearer \(c.token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 30
        return r
    }

    public static func me(_ c: Config) -> URLRequest { request(c, "user/me") }

    public static func searchCodes(_ c: Config, text: String, page: Int) -> URLRequest {
        request(c, "task/search-for-time-tracking",
                query: [("searchText", text), ("$page", String(page)), ("$pagesize", "500"), ("$expand", "project")])
    }

    public static func entries(_ c: Config, day: Day, page: Int = 1) -> URLRequest {
        request(c, "time-tracking-item/get-by-date",
                query: [("startDate", day.string), ("endDate", day.string),
                        ("$page", String(page)), ("$pagesize", "500")])
    }

    public static func status(_ c: Config, userID: Int, day: Day) -> URLRequest {
        request(c, "approval/timesheets/get-status-by-dates",
                query: [("employeeUserId", String(userID)), ("dates", day.string)])
    }

    public static func registration(_ c: Config, id: Int) -> URLRequest { request(c, "time-registration/\(id)") }

    public static func create(_ c: Config, _ reg: NewRegistration) -> URLRequest {
        var r = request(c, "time-registration", method: "POST")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "ID": reg.id.uuidString.lowercased(),
            "TaskID": reg.taskID,
            "UserID": reg.userID,
            "Date": reg.day.apiDateTime,
            "Hours": Double(reg.minutes) / 60,
            "Minutes": reg.minutes,
            "Comment": reg.comment,
            "AdditionalComment": reg.comment,
            "GroupType": 1,
            "TimeTrackingFormat": 0,
            "Factor": 100,
        ]
        r.httpBody = try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    public static func delete(_ c: Config, guid: UUID) -> URLRequest {
        request(c, "time-registration/\(guid.uuidString.lowercased())", method: "DELETE")
    }
}

// MARK: - Decoding

public struct DecodeError: Error, CustomStringConvertible {
    public let description: String
}

public enum Decode {
    private static func object(_ data: Data) throws -> [String: Any] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DecodeError(description: "unexpected response from TimeLog (not a JSON object)")
        }
        return o
    }

    private static func properties(_ data: Data) throws -> [String: Any] {
        guard let p = try object(data)["Properties"] as? [String: Any] else {
            throw DecodeError(description: "unexpected response from TimeLog (no Properties)")
        }
        return p
    }

    private static func entities(_ o: [String: Any]) throws -> [[String: Any]] {
        // TimeLog omits Entities entirely when a list is empty.
        guard let list = o["Entities"] as? [[String: Any]] else { return [] }
        return list.map { $0["Properties"] as? [String: Any] ?? [:] }
    }

    private static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let s = v as? String { return Int(s) }
        return nil
    }

    private static func string(_ v: Any?) -> String { (v as? String) ?? "" }

    private static func require<T>(_ v: T?, _ field: String) throws -> T {
        guard let v else { throw DecodeError(description: "unexpected response from TimeLog (missing \(field))") }
        return v
    }

    public static func user(_ data: Data) throws -> User {
        let p = try properties(data)
        return User(userID: try require(int(p["UserID"]), "UserID"),
                    firstName: string(p["FirstName"]).trimmingCharacters(in: .whitespaces))
    }

    public static func codes(_ data: Data) throws -> (codes: [Code], totalPages: Int) {
        let o = try object(data)
        let pages = int((o["Properties"] as? [String: Any])?["TotalPage"]) ?? 1
        let codes = try entities(o).map { p in
            Code(taskId: try require(int(p["TaskID"]), "TaskID"),
                 code: string(p["No"]),
                 name: string(p["Name"]),
                 parent: string(p["ParentFullName"]),
                 projectId: int(p["ProjectID"]) ?? 0,
                 commentRequired: (p["AdditionalTextIsRequired"] as? Bool) ?? false,
                 favourite: (p["IsFavourite"] as? Bool) ?? false,
                 project: string((p["Project"] as? [String: Any])?["Name"]))
        }
        return (codes, pages)
    }

    public static func entries(_ data: Data) throws -> [Entry] { try entriesPage(data).entries }

    public static func entriesPage(_ data: Data) throws -> (entries: [Entry], totalPages: Int) {
        let o = try object(data)
        let pages = int((o["Properties"] as? [String: Any])?["TotalPage"]) ?? 1
        let entries = try entities(o).map { p in
            Entry(registrationID: try require(int(p["TimeRegistrationID"]), "TimeRegistrationID"),
                  taskID: int(p["TaskID"]) ?? 0,
                  code: string(p["TaskNo"]),
                  taskName: string(p["TaskName"]),
                  projectName: string(p["ProjectName"]),
                  minutes: try require(int(p["Minutes"]), "Minutes"),
                  comment: string(p["Comment"]))
        }
        return (entries, pages)
    }

    public static func status(_ data: Data, day: Day) throws -> String {
        let match = try entities(object(data)).first { string($0["Date"]).hasPrefix(day.string) }
        return try require(match?["ApprovalStatus"] as? String, "ApprovalStatus for \(day)")
    }

    public static func guid(_ data: Data) throws -> UUID {
        let p = try properties(data)
        return try require(UUID(uuidString: string(p["TimeRegistrationGUID"])), "TimeRegistrationGUID")
    }
}

// MARK: - Responses

/// Turns non-JSON responses (e.g. the web app's HTML) and API errors into readable errors.
public func checkResponse(data: Data, response: HTTPURLResponse) throws {
    let url = response.url?.absoluteString ?? "?"
    let contentType = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
    if !data.isEmpty && !contentType.contains("json") {
        throw TimelogError.notJSON(url: url)
    }
    guard (200..<300).contains(response.statusCode) else {
        var message = "(no details)"
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let details = (o["Details"] as? [Any])?.map { "\($0)" } ?? []
            message = ([o["Message"] as? String].compactMap { $0 } + details).joined(separator: "; ")
        }
        if response.statusCode == 401 {
            message += " — check the token in ~/.timelog-pat (expired or revoked?)"
        }
        throw TimelogError.http(status: response.statusCode, message: message)
    }
}

// MARK: - Client

public struct HTTPTimelogAPI: TimelogAPI {
    let config: Config
    let session: URLSession

    /// No response cache: a stale copy of a day could make `replace` miss entries,
    /// and employer data shouldn't be written to ~/Library/Caches.
    public static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }

    public init(config: Config, session: URLSession = HTTPTimelogAPI.makeSession()) {
        self.config = config
        self.session = session
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DecodeError(description: "non-HTTP response from \(request.url?.absoluteString ?? "?")")
        }
        try checkResponse(data: data, response: http)
        return data
    }

    public func currentUser() async throws -> User { try Decode.user(await send(Requests.me(config))) }

    public func searchCodes(text: String, page: Int) async throws -> (codes: [Code], totalPages: Int) {
        try Decode.codes(await send(Requests.searchCodes(config, text: text, page: page)))
    }

    public func entries(on day: Day) async throws -> [Entry] {
        var all: [Entry] = []
        var page = 1
        while true {
            let result = try Decode.entriesPage(await send(Requests.entries(config, day: day, page: page)))
            all += result.entries
            if page >= result.totalPages { return all }
            page += 1
        }
    }

    public func approvalStatus(userID: Int, day: Day) async throws -> String {
        try Decode.status(await send(Requests.status(config, userID: userID, day: day)), day: day)
    }

    public func registrationGUID(registrationID: Int) async throws -> UUID {
        try Decode.guid(await send(Requests.registration(config, id: registrationID)))
    }

    public func create(_ r: NewRegistration) async throws { _ = try await send(Requests.create(config, r)) }

    public func delete(guid: UUID) async throws { _ = try await send(Requests.delete(config, guid: guid)) }
}
