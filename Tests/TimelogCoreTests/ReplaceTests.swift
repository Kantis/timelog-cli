import Foundation
import Testing
@testable import TimelogCore

private let day = Day("2026-12-01")!
private let entryA = Entry(registrationID: 1, taskID: 309, code: "0310", taskName: "Maintenance",
                           projectName: "Betala Senare", minutes: 60, comment: "a")
private let entryB = Entry(registrationID: 2, taskID: 1864, code: "1865", taskName: "Migrate",
                           projectName: "BC27", minutes: 30, comment: "b")
private let report = [
    ResolvedEntry(code: code(309, "0310"), minutes: 45, comment: "new 1"),
    ResolvedEntry(code: code(1864, "1865"), minutes: 15, comment: "new 2"),
]

private func dayWithAB() -> FakeAPI {
    let api = FakeAPI()
    api.seed(day, [entryA, entryB])
    api.knownCodes = [309: code(309, "0310"), 1864: code(1864, "1865")]
    return api
}

private func isCreate(_ s: String) -> Bool { s.hasPrefix("create") }
private func isDelete(_ s: String) -> Bool { s.hasPrefix("delete") }

@Test func planListsRemoveAndAdd() async throws {
    let api = dayWithAB()
    api.user = User(userID: 42, firstName: "E")

    let plan = try await makePlan(api: api, day: day, entries: report)

    #expect(plan.remove == [entryA, entryB])
    #expect(plan.add.count == 2)
    #expect(plan.minutesBefore == 90)
    #expect(plan.minutesAfter == 60)
    #expect(Set(plan.add.map(\.id)).count == 2)
    #expect(plan.add.allSatisfy { $0.userID == 42 && $0.day == day })
    #expect(plan.add.map(\.taskID) == [309, 1864])
    #expect(plan.add.map(\.comment) == ["new 1", "new 2"])
}

@Test func refusesWhenNotOpen() async throws {
    let api = dayWithAB()
    api.status[day] = "Submitted"

    await #expect(throws: TimelogError.self) {
        _ = try await makePlan(api: api, day: day, entries: report)
    }
    #expect(!api.calls.contains(where: isCreate))
    #expect(!api.calls.contains(where: isDelete))
}

@Test func createsBeforeDeleting() async throws {
    let api = dayWithAB()
    let plan = try await makePlan(api: api, day: day, entries: report)

    try await execute(plan, api: api)

    let lastCreate = api.calls.lastIndex(where: isCreate)!
    let firstDelete = api.calls.firstIndex(where: isDelete)!
    #expect(lastCreate < firstDelete)
    #expect(api.entriesByDay[day]!.map(\.comment) == ["new 1", "new 2"])
}

@Test func rollsBackOnCreateFailure() async throws {
    let api = dayWithAB()
    api.failCreateAfter = 1
    let plan = try await makePlan(api: api, day: day, entries: report)

    await #expect(throws: (any Error).self) { try await execute(plan, api: api) }

    #expect(api.entriesByDay[day]! == [entryA, entryB])
    #expect(api.calls.filter(isDelete).contains("delete \(plan.add[0].id)"))
}

@Test func rollbackOfUnstoredCreateIsClean() async throws {
    let api = dayWithAB()
    api.failCreateAfter = 1
    let plan = try await makePlan(api: api, day: day, entries: report)

    do {
        try await execute(plan, api: api)
        Issue.record("expected failure")
    } catch {
        #expect(error is FakeFailure, "got \(error)")
    }
    #expect(api.entriesByDay[day]! == [entryA, entryB])
}

@Test func rollsBackCreateThatFailedAfterStoring() async throws {
    let api = dayWithAB()
    api.createStoresThenFails = 1
    let plan = try await makePlan(api: api, day: day, entries: report)

    await #expect(throws: (any Error).self) { try await execute(plan, api: api) }

    #expect(api.entriesByDay[day]! == [entryA, entryB])
}

@Test func deleteFailureReportsRemaining() async throws {
    let api = dayWithAB()
    api.failDeleteOf = [api.guid(of: entryB)]
    let plan = try await makePlan(api: api, day: day, entries: report)

    do {
        try await execute(plan, api: api)
        Issue.record("expected failure")
    } catch let TimelogError.partial(message) {
        #expect(message.contains("2"))
        #expect(!message.contains("registration 1 "))
    }
    let left = api.entriesByDay[day]!
    #expect(left.contains(entryB))
    #expect(!left.contains(entryA))
    #expect(left.filter { $0.comment.hasPrefix("new") }.count == 2)
}

@Test func emptyReportClearsDay() async throws {
    let api = dayWithAB()
    let plan = try await makePlan(api: api, day: day, entries: [])

    try await execute(plan, api: api)

    #expect(plan.add.isEmpty)
    #expect(api.entriesByDay[day]!.isEmpty)
}
