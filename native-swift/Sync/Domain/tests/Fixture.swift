import Foundation

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        let value = try result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}
