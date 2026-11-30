import Testing
@testable import TimelogCore

func code(_ taskId: Int, _ no: String) -> Code {
    Code(taskId: taskId, code: no, name: "task \(no)", parent: "", projectId: 1,
         commentRequired: true, favourite: false)
}

@Test func searchesEachDigitAndDedups() async throws {
    let api = FakeAPI()
    let c0310 = code(309, "0310"), c1865 = code(1864, "1865")
    for q in ["0", "3"] { api.codesByQuery[q] = [[c0310]] }
    for q in ["5", "6", "8"] { api.codesByQuery[q] = [[c1865]] }
    api.codesByQuery["1"] = [[c1865, c0310]]

    let codes = try await fetchAllCodes(api)

    #expect(codes.map(\.code) == ["0310", "1865"])
    #expect(api.calls == (0...9).map { "search \($0) 1" })
}

@Test func followsPaging() async throws {
    let api = FakeAPI()
    api.codesByQuery["1"] = [[code(1, "1001")], [code(2, "1002")]]

    let codes = try await fetchAllCodes(api)

    #expect(codes.map(\.code) == ["1001", "1002"])
    #expect(api.calls.contains("search 1 2"))
    #expect(!api.calls.contains("search 1 3"))
}
