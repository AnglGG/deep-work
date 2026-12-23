import Foundation

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () async throws -> Bool) async throws {
        advanced(); let value = try await result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}
