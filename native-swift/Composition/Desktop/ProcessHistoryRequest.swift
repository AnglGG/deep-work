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
            let response = handleHistoryRequest(request)
            operation = "write_response"
            try JSONEncoder().encode(response).write(to: destination, options: .withoutOverwriting)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        } catch {
            // A lost response may follow a committed edit; report without retrying the mutation.
            onDiagnostic(operation, (error as NSError).code)
        }
    }
}
