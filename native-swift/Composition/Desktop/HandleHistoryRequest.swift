import Foundation
import NativeApp

extension LocalHistoryMailbox {
    func handleHistoryRequest(_ request: Request) -> Response {
        guard request.token == token else { return Response(ok: false, error: "unauthorized", record: nil) }
        if let response = handleFocusRequest(request) { return response }
        if request.operation == "notch" {
            guard let status = notchDiagnostics() else { return Response(ok: false, error: "unavailable", record: nil) }
            return Response(ok: true, error: nil, record: nil, notch: status)
        }
        guard let recordID = request.id else { return Response(ok: false, error: "invalid_fields", record: nil) }
        do {
            let record: HistoryBridge.Snapshot
            switch request.operation {
            case "read": record = try bridge.read(id: recordID)
            case "register":
                guard let start = request.start, let end = request.end, let kind = request.kind, let objective = request.objective else {
                    return Response(ok: false, error: "invalid_fields", record: nil)
                }
                record = try bridge.register(id: recordID, start: start, end: end, kind: kind, objective: objective)
            case "keep_calendar":
                guard let version = request.version else { return Response(ok: false, error: "invalid_fields", record: nil) }
                record = try bridge.keepCalendar(id: recordID, version: version)
            case "edit":
                guard let version = request.version, let objective = request.objective,
                      let kind = request.kind, let note = request.note else {
                    return Response(ok: false, error: "invalid_fields", record: nil)
                }
                record = try bridge.edit(id: recordID, version: version, objective: objective, kind: kind, note: note)
            default: return Response(ok: false, error: "unknown_operation", record: nil)
            }
            return Response(ok: true, error: nil, record: record)
        } catch HistoryBridge.Failure.unavailable { return Response(ok: false, error: "unavailable", record: nil) }
        catch HistoryBridge.Failure.conflict { return Response(ok: false, error: "conflict", record: nil) }
        catch HistoryBridge.Failure.invalidFields { return Response(ok: false, error: "invalid_fields", record: nil) }
        catch HistoryBridge.Failure.overlap { return Response(ok: false, error: "overlap", record: nil) }
        catch {
            onDiagnostic("handle_request", (error as NSError).code)
            return Response(ok: false, error: "failed", record: nil)
        }
    }
}
