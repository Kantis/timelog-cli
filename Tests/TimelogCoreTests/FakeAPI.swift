import Foundation
@testable import TimelogCore

struct FakeFailure: Error, CustomStringConvertible {
    let description: String
}

/// In-memory TimeLog: creates and deletes change the day, every call is logged.
final class FakeAPI: TimelogAPI, @unchecked Sendable {
    private let lock = NSLock()

    var user = User(userID: 1591, firstName: "Emil")
    var codesByQuery: [String: [[Code]]] = [:]     // query → pages
    var knownCodes: [Int: Code] = [:]              // taskID → code, used to fill created entries
    var entriesByDay: [Day: [Entry]] = [:]
    var status: [Day: String] = [:]                // default "Open"
    var guids: [Int: UUID] = [:]                   // registrationID → GUID
    var failCreateAfter: Int?                      // throw on the (n+1)th create
    var failDeleteOf: Set<UUID> = []
    var createStoresThenFails: Int?                // the (n+1)th create stores the entry, then throws (e.g. timeout)
    private(set) var calls: [String] = []

    private var creates = 0
    private var nextRegistrationID = 1000

    /// Puts existing entries on a day and gives each a GUID.
    func seed(_ day: Day, _ entries: [Entry]) {
        entriesByDay[day] = entries
        for e in entries { guids[e.registrationID] = UUID() }
    }

    func guid(of e: Entry) -> UUID { guids[e.registrationID]! }

    private func log(_ s: String) { lock.withLock { calls.append(s) } }

    func currentUser() async throws -> User {
        log("me")
        return user
    }

    func searchCodes(text: String, page: Int) async throws -> (codes: [Code], totalPages: Int) {
        log("search \(text) \(page)")
        let pages = codesByQuery[text] ?? []
        let codes = page <= pages.count ? pages[page - 1] : []
        return (codes, max(pages.count, 1))
    }

    func entries(on day: Day) async throws -> [Entry] {
        log("entries \(day)")
        return lock.withLock { entriesByDay[day] ?? [] }
    }

    func approvalStatus(userID: Int, day: Day) async throws -> String {
        log("status \(userID) \(day)")
        return status[day] ?? "Open"
    }

    func registrationGUID(registrationID: Int) async throws -> UUID {
        log("guid \(registrationID)")
        guard let g = lock.withLock({ guids[registrationID] }) else {
            throw FakeFailure(description: "no registration \(registrationID)")
        }
        return g
    }

    func create(_ r: NewRegistration) async throws {
        log("create \(r.taskID) \(r.minutes)")
        try lock.withLock {
            if let n = failCreateAfter, creates >= n {
                throw FakeFailure(description: "create failed")
            }
            let storeThenFail = createStoresThenFails == creates
            creates += 1
            nextRegistrationID += 1
            let code = knownCodes[r.taskID]
            let entry = Entry(registrationID: nextRegistrationID, taskID: r.taskID, code: code?.code ?? "",
                              taskName: code?.name ?? "", projectName: "", minutes: r.minutes, comment: r.comment)
            entriesByDay[r.day, default: []].append(entry)
            guids[nextRegistrationID] = r.id
            if storeThenFail { throw FakeFailure(description: "timed out") }
        }
    }

    func delete(guid: UUID) async throws {
        log("delete \(guid)")
        try lock.withLock {
            if failDeleteOf.contains(guid) { throw FakeFailure(description: "delete failed") }
            guard let id = guids.first(where: { $0.value == guid })?.key else {
                // The real API answers 500 (not 404) for an unknown GUID.
                throw TimelogError.http(status: 500, message: "Unknown error occur in system, please contact system administrator.")
            }
            guids[id] = nil
            for (day, list) in entriesByDay { entriesByDay[day] = list.filter { $0.registrationID != id } }
        }
    }
}
