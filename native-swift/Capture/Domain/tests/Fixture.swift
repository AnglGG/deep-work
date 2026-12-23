import Foundation

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); let value = try result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}

func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c
}

func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
