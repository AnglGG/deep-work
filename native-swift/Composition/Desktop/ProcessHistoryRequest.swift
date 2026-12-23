import Foundation
import NativeApp

extension LocalHistoryMailbox {
    func processHistoryRequest(name: String, requestID: String) {
        let manager = FileManager.default
        let requestURL = directory.appendingPathComponent(name)
        let claimed = directory.appendingPathComponent(requestID + ".processing")
        var operation = "claim_request"
        do {
            try manager.moveItem(at: requestURL, to: claimed)
            defer {
                do { try manager.removeItem(at: claimed) }
                catch { onDiagnostic("remove_claimed_request", (error as NSError).code) }
            }
            operation = "read_request"
            let attributes = try manager.attributesOfItem(atPath: claimed.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  attributes[.ownerAccountName] as? String == NSUserName(),
                  ((attributes[.size] as? NSNumber)?.intValue ?? 65537) <= 65536 else {
                onDiagnostic("validate_request", 1)
                return
            }
            let request = try JSONDecoder().decode(Request.self, from: Data(contentsOf: claimed))
            let destination = directory.appendingPathComponent(requestID + ".response")
            // A pre-existing response is never replaced.
            guard !manager.fileExists(atPath: destination.path) else { return }
            if request.operation == "focus_sync" {
                // Reading the origins takes seconds (network): the answer is written when it ends, off this scan.
                Task { @MainActor in self.writeResponse(await self.handleSyncRequest(request), to: destination) }
                return
            }
            if request.operation.hasPrefix("assistant_") {
                Task { @MainActor in self.writeResponse(await self.handleAssistantRequest(request), to: destination) }
                return
            }
            writeResponse(handleHistoryRequest(request), to: destination)
        } catch {
            onDiagnostic(operation, (error as NSError).code)
        }
    }

    func writeResponse(_ response: Response, to destination: URL) {
        do {
            // Under its name only once whole: the client reads it as soon as it appears. A move never replaces a file.
            let partial = destination.deletingPathExtension().appendingPathExtension("partial")
            defer { try? FileManager.default.removeItem(at: partial) }
            try JSONEncoder().encode(response).write(to: partial, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: partial.path)
            try FileManager.default.moveItem(at: partial, to: destination)
        } catch {
            // A lost response may follow a committed edit; report without retrying the mutation.
            onDiagnostic("write_response", (error as NSError).code)
        }
    }
}
