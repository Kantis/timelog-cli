import Foundation

/// All codes the user can report on. TimeLog's search needs non-empty text and is a substring
/// match, so search once per digit (every task number contains one) and merge.
public func fetchAllCodes(_ api: TimelogAPI) async throws -> [Code] {
    var byTask: [Int: Code] = [:]
    for digit in 0...9 {
        var page = 1
        while true {
            let result = try await api.searchCodes(text: String(digit), page: page)
            for c in result.codes where byTask[c.taskId] == nil { byTask[c.taskId] = c }
            if page >= result.totalPages { break }
            page += 1
        }
    }
    return byTask.values.sorted { ($0.code, $0.taskId) < ($1.code, $1.taskId) }
}
