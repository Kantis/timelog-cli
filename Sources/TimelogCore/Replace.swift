import Foundation

/// What `replace` will do to a day: remove every existing entry, add the report's entries.
public struct ReplacePlan: Equatable, Sendable {
    public let day: Day
    public let userID: Int
    public let remove: [Entry]
    public let add: [NewRegistration]
    public var minutesBefore: Int { remove.reduce(0) { $0 + $1.minutes } }
    public var minutesAfter: Int { add.reduce(0) { $0 + $1.minutes } }
}

/// Builds the plan. Refuses unless the day is still open (not submitted or approved).
public func makePlan(api: TimelogAPI, day: Day, entries: [ResolvedEntry]) async throws -> ReplacePlan {
    let user = try await api.currentUser()
    let status = try await api.approvalStatus(userID: user.userID, day: day)
    guard status == "Open" else {
        throw TimelogError.refused("\(day) has approval status '\(status)'; only Open days can be replaced")
    }
    let existing = try await api.entries(on: day)
    let add = entries.map {
        NewRegistration(id: UUID(), taskID: $0.code.taskId, userID: user.userID, day: day,
                        minutes: $0.minutes, comment: $0.comment)
    }
    return ReplacePlan(day: day, userID: user.userID, remove: existing, add: add)
}

/// Creates the new entries first, so a failure leaves the original day intact (anything already
/// created is rolled back). Only then deletes the old entries.
public func execute(_ plan: ReplacePlan, api: TimelogAPI) async throws {
    var created: [NewRegistration] = []
    for r in plan.add {
        do {
            try await api.create(r)
            created.append(r)
        } catch {
            var rollbackFailures: [String] = []
            for c in created.reversed() {
                do { try await api.delete(guid: c.id) } catch { rollbackFailures.append("\(c.id): \(error)") }
            }
            // The failed create may still have been stored (e.g. a timeout after the server saved it).
            // Re-read the day and delete any new entry carrying one of our IDs. (Deleting an unknown
            // ID can't be used as a probe: TimeLog answers 500, not 404.)
            do {
                let ours = Set(plan.add.map(\.id))
                let original = Set(plan.remove.map(\.registrationID))
                for e in try await api.entries(on: plan.day) where !original.contains(e.registrationID) {
                    let guid = try await api.registrationGUID(registrationID: e.registrationID)
                    if ours.contains(guid) { try await api.delete(guid: guid) }
                }
            } catch {
                rollbackFailures.append("checking \(plan.day) for a partially created entry: \(error)")
            }
            guard rollbackFailures.isEmpty else {
                throw TimelogError.partial(
                    "creating an entry failed (\(error)) and rolling back failed for: "
                    + rollbackFailures.joined(separator: "; ")
                    + ". \(plan.day) now has both old entries and some new ones — check with `timelog day \(plan.day)`.")
            }
            throw error
        }
    }

    var remaining: [String] = []
    for e in plan.remove {
        do {
            let guid = try await api.registrationGUID(registrationID: e.registrationID)
            try await api.delete(guid: guid)
        } catch {
            remaining.append("registration \(e.registrationID) (\(e.code), \(e.minutes) min): \(error)")
        }
    }
    if !remaining.isEmpty {
        throw TimelogError.partial(
            "new entries were added, but these old entries could not be deleted:\n  "
            + remaining.joined(separator: "\n  ")
            + "\nRerun the same report to finish replacing \(plan.day).")
    }
}
