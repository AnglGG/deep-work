import Foundation
import TasksAdapter
import TasksDomain

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); let value = try result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}

struct Reply {
    var status = 200
    var json: Any = [String: Any]()
    var headers: [String: String] = [:]
    var lost = false
}

/// Records every request; the handler answers like the origin would. `lost` applies the request and then drops
/// the answer, as a timeout after the server already processed it.
final class StubTransport: TaskTransport {
    var requests: [URLRequest] = []
    var handler: (URLRequest) throws -> Reply = { _ in Reply() }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let reply = try handler(request)
        if reply.lost { throw TaskSourceError.network("lost response") }
        let data = try JSONSerialization.data(withJSONObject: reply.json)
        return (data, HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!)
    }
}

extension URLRequest {
    var path: String { url!.path }
    var form: [String: String] {
        var values: [String: String] = [:]
        for pair in String(decoding: httpBody ?? Data(), as: UTF8.self).split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding! }
            values[parts[0]] = parts.count > 1 ? parts[1] : ""
        }
        return values
    }
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: httpBody ?? Data())) as? [String: Any] ?? [:] }
    var commands: [[String: Any]] {
        form["commands"].flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] } ?? []
    }
}

final class MemorySecrets: TaskSecretStore {
    var values: [String: String] = [:]
    func read(service: String, account: String) throws -> String? { values[service + "/" + account] }
    func write(_ value: String?, service: String, account: String) throws { values[service + "/" + account] = value }
}

var testCalendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

func engine(_ root: URL, _ name: String, _ sources: [TaskSource]) throws -> TaskSyncEngine {
    let directory = root.appendingPathComponent(name); try? FileManager.default.removeItem(at: directory)
    let store = TaskStore(directory: directory); try store.load()
    return TaskSyncEngine(store: store, sources: sources, now: { ISO8601DateFormatter().date(from: "2026-11-08T10:00:00Z")! },
                          calendar: testCalendar, sleep: { _ in })
}
