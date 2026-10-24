import Foundation

final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ condition: @autoclosure () -> Bool) throws {
        let result = condition()
        values.append(["name": name, "passed": result])
        if !result { throw NSError(domain: name, code: 1) }
    }
}
