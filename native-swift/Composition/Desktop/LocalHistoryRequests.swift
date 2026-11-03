import Foundation
import NativeApp

extension LocalHistoryMailbox {
    func processRequest(name: String, id: String) {
        let manager = FileManager.default
        let requestURL = directory.appendingPathComponent(name)
        let claimed = directory.appendingPathComponent(id + ".processing")
        do {
            try manager.moveItem(at: requestURL, to: claimed)
            defer { try? manager.removeItem(at: claimed) }
            let attrs = try manager.attributesOfItem(atPath: claimed.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  attrs[.ownerAccountName] as? String == NSUserName(),
                  ((attrs[.size] as? NSNumber)?.intValue ?? 65537) <= 65536 else { return }
            let request = try JSONDecoder().decode(Request.self, from: Data(contentsOf: claimed))
            let destination = directory.appendingPathComponent(id + ".response")
            // A pre-existing response is never replaced.
            guard !manager.fileExists(atPath: destination.path) else { return }
            let response = handle(request)
            try JSONEncoder().encode(response).write(to: destination, options: .withoutOverwriting)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        } catch { /* A lost response can follow a successful write; the client must reread. */ }
    }
    func handle(_ request: Request) -> Response {
        guard request.token == token else { return Response(ok: false, error: "unauthorized", record: nil) }
        if request.operation == "notch" {
            guard let status = notchDiagnostics() else { return Response(ok: false, error: "unavailable", record: nil) }
            return Response(ok: true, error: nil, record: nil, notch: status)
        }
        guard let id = request.id else { return Response(ok: false, error: "invalid_fields", record: nil) }
        do {
            let record: HistoryBridge.Snapshot
            switch request.operation {
            case "read": record = try bridge.read(id: id)
            case "keep_calendar":
                guard let version = request.version else { return Response(ok: false, error: "invalid_fields", record: nil) }
                record = try bridge.keepCalendar(id: id, version: version)
            case "edit":
                guard let version = request.version, let objective = request.objective,
                      let kind = request.kind, let note = request.note else {
                    return Response(ok: false, error: "invalid_fields", record: nil)
                }
                record = try bridge.edit(id: id, version: version, objective: objective, kind: kind, note: note)
            default: return Response(ok: false, error: "unknown_operation", record: nil)
            }
            return Response(ok: true, error: nil, record: record)
        } catch HistoryBridge.Failure.unavailable { return Response(ok: false, error: "unavailable", record: nil) }
        catch HistoryBridge.Failure.conflict { return Response(ok: false, error: "conflict", record: nil) }
        catch HistoryBridge.Failure.invalidFields { return Response(ok: false, error: "invalid_fields", record: nil) }
        catch { return Response(ok: false, error: "failed", record: nil) }
    }
}
