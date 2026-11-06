import Foundation

extension LocalHistoryMailbox {
    public func process() {
        requestScanCount += 1
        let files: [String]
        do { files = try FileManager.default.contentsOfDirectory(atPath: directory.path) }
        catch {
            onDiagnostic("list_requests", (error as NSError).code)
            return
        }
        let requests = files.filter { name in
            name.hasSuffix(".request") && UUID(uuidString: String(name.dropLast(".request".count))) != nil
        }
        for name in requests.sorted().prefix(64) {
            let requestID = String(name.dropLast(".request".count))
            guard UUID(uuidString: requestID) != nil else { continue }
            processHistoryRequest(name: name, requestID: requestID)
        }
    }
}
