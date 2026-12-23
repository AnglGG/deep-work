import Foundation
import CloudKit

/// The few things asked of a CloudKit private database, so tests answer them without iCloud.
@MainActor protocol CloudShelf: AnyObject {
    func createZone(_ zone: CKRecordZone) async throws
    /// Each record's own result: one that fails does not stop the others.
    func modify(save: [CKRecord], delete: [CKRecord.ID], policy: CKModifyRecordsOperation.RecordSavePolicy) async throws
        -> (saved: [CKRecord.ID: Result<Void, Error>], deleted: [CKRecord.ID: Result<Void, Error>])
    func record(_ id: CKRecord.ID) async throws -> CKRecord
    /// One page of what changed since `token` (an archived server token).
    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> CloudPage
    func subscribe(_ subscription: CKSubscription) async throws
}

struct CloudPage {
    var records: [Result<CKRecord, Error>], deleted: [(id: CKRecord.ID, type: String)], token: Data, more: Bool
}

/// The real one.
@MainActor final class PrivateCloudShelf: CloudShelf {
    private let database: CKDatabase
    init(container: String) { database = CKContainer(identifier: container).privateCloudDatabase }
    func createZone(_ zone: CKRecordZone) async throws { _ = try await database.save(zone) }
    func modify(save: [CKRecord], delete: [CKRecord.ID], policy: CKModifyRecordsOperation.RecordSavePolicy) async throws
        -> (saved: [CKRecord.ID: Result<Void, Error>], deleted: [CKRecord.ID: Result<Void, Error>]) {
        let result = try await database.modifyRecords(saving: save, deleting: delete, savePolicy: policy, atomically: false)
        return (result.saveResults.mapValues { $0.map { _ in } }, result.deleteResults)
    }
    func record(_ id: CKRecord.ID) async throws -> CKRecord { try await database.record(for: id) }
    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> CloudPage {
        let since = try token.flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        let page = try await database.recordZoneChanges(inZoneWith: zone, since: since)
        return CloudPage(records: page.modificationResultsByID.values.map { $0.map(\.record) }, deleted: page.deletions.map { ($0.recordID, $0.recordType) },
                         token: try NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true), more: page.moreComing)
    }
    func subscribe(_ subscription: CKSubscription) async throws { _ = try await database.save(subscription) }
}
