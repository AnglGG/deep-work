import Foundation
import CloudKit

/// `SyncTransport` over the private database of Ángel's iCloud: a zone of its own, a record per order and one record
/// with the photo. What travels goes in `encryptedValues`, so CloudKit's console shows no titles.
public final class CloudSyncTransport: SyncTransport {
    public static let zoneName = "DeepWork"
    static let orderType = "Order", photoType = "Photo", field = "data"
    /// CloudKit refuses records over 1 MB; this leaves room for the rest of the record.
    static let largest = 900_000
    /// CloudKit takes at most 400 records per request.
    static let batch = 200, attempts = 3
    /// A wait longer than this is left for the next sync instead of holding this one.
    static let longestWait: TimeInterval = 10

    private let shelf: CloudShelf, zone = CKRecordZone(zoneName: CloudSyncTransport.zoneName), sleep: (TimeInterval) async -> Void
    private var photoID: CKRecord.ID { CKRecord.ID(recordName: "photo", zoneID: zone.zoneID) }
    /// Orders this process knows are there: they are not sent again on every sync while the Mac is off.
    private var there = Set<String>()
    private var zoneReady = false

    /// Needs the container in the app's signature (docs/SYNC-CLOUDKIT.md): without it every call fails.
    public convenience init(container: String) { self.init(shelf: PrivateCloudShelf(container: container)) }
    init(shelf: CloudShelf, sleep: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1e9)) }) { self.shelf = shelf; self.sleep = sleep }

    /// Silent pushes when the other end writes; asking again for the same one is harmless. `name`: «mac» or «iphone».
    /// They are only a hint (the system may drop them): sync also on opening and now and then.
    public func subscribe(as name: String) async throws {
        try await inZone { shelf in
            let subscription = CKRecordZoneSubscription(zoneID: self.zone.zoneID, subscriptionID: "sync-" + name), info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            subscription.notificationInfo = info
            try await shelf.subscribe(subscription)
        }
    }
    /// Whether a remote notification is one of these.
    public static func isSync(_ userInfo: [AnyHashable: Any]) -> Bool {
        CKNotification(fromRemoteNotificationDictionary: userInfo)?.subscriptionID?.hasPrefix("sync-") == true
    }

    public func send(_ parcels: [SyncParcel]) async throws {
        let new = parcels.filter { !there.contains($0.id) }
        for start in stride(from: 0, to: new.count, by: Self.batch) {
            let records = new[start..<min(new.count, start + Self.batch)].map { parcel -> CKRecord in
                let record = CKRecord(recordType: Self.orderType, recordID: self.id(parcel.id))
                record.encryptedValues[Self.field] = parcel.data
                return record
            }
            try await inZone { shelf in
                // An order never changes: one that is already there is the same one.
                let result = try await shelf.modify(save: records, delete: [], policy: .ifServerRecordUnchanged)
                var first: Error?
                for record in records {
                    switch result.saved[record.recordID] {
                    case .success: self.there.insert(record.recordID.recordName)
                    case let .failure(error) where Self.code(error) == .serverRecordChanged: self.there.insert(record.recordID.recordName)
                    case let .failure(error): first = first ?? error
                    case nil: first = first ?? CKError(.partialFailure)
                    }
                }
                if let first { throw first }
            }
        }
    }
    public func remove(_ ids: [String]) async throws {
        for start in stride(from: 0, to: ids.count, by: Self.batch) {
            let batch = ids[start..<min(ids.count, start + Self.batch)].map(id)
            try await inZone { shelf in
                let result = try await shelf.modify(save: [], delete: batch, policy: .ifServerRecordUnchanged)
                for case let .failure(error) in result.deleted.values where Self.code(error) != .unknownItem { throw error }
            }
            there.subtract(batch.map(\.recordName))
        }
    }
    public func photo() async throws -> Data? {
        try await inZone { shelf in
            do {
                guard let data = try await shelf.record(self.photoID).encryptedValues[Self.field] as? Data else { return nil }
                return try (data as NSData).decompressed(using: .lzfse) as Data
            } catch where Self.code(error) == .unknownItem { return nil }
        }
    }
    public func publish(_ photo: Data) async throws {
        let data = try (photo as NSData).compressed(using: .lzfse) as Data
        guard data.count <= Self.largest else { throw SyncTransportError.blocked("Hay demasiadas tareas para enviarlas al iPhone") }
        try await inZone { shelf in
            let record = CKRecord(recordType: Self.photoType, recordID: self.photoID)
            record.encryptedValues[Self.field] = data
            // Only the Mac writes it, so it replaces whatever is there.
            if case let .failure(error)? = try await shelf.modify(save: [record], delete: [], policy: .allKeys).saved[self.photoID] { throw error }
        }
    }
    public func orders(since token: Data?) async throws -> SyncOrderBatch {
        try await inZone { shelf in
            do { return try await self.read(shelf, token) }
            catch where token != nil && Self.code(error) == .changeTokenExpired { return try await self.read(shelf, nil) }
        }
    }
    private func read(_ shelf: CloudShelf, _ token: Data?) async throws -> SyncOrderBatch {
        var parcels: [String: SyncParcel] = [:], removed = Set<String>(), next = token, more = true
        while more {
            let page = try await shelf.changes(in: zone.zoneID, since: next)
            for result in page.records {
                // One that cannot be read stops here: going past it would lose it.
                let record = try result.get()
                guard record.recordType == Self.orderType, let data = record.encryptedValues[Self.field] as? Data else { continue }
                parcels[record.recordID.recordName] = SyncParcel(id: record.recordID.recordName, data: data); removed.remove(record.recordID.recordName)
            }
            for gone in page.deleted where gone.type == Self.orderType { parcels[gone.id.recordName] = nil; removed.insert(gone.id.recordName) }
            next = page.token; more = page.more
        }
        return SyncOrderBatch(parcels: Array(parcels.values), removed: Array(removed), token: next, complete: token == nil)
    }

    private func id(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zone.zoneID) }

    /// Runs `work`, making the zone the first time (or again, if it was deleted), and trying again what is worth it.
    private func inZone<T>(_ work: @MainActor (CloudShelf) async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            attempt += 1
            do {
                if !zoneReady { try await shelf.createZone(zone); zoneReady = true }
                return try await work(shelf)
            } catch let error as SyncTransportError { throw error } catch {
                switch Self.code(error) {
                case .zoneNotFound, .userDeletedZone:
                    // Everything in it went with it: the queue still has what the Mac did not answer.
                    zoneReady = false; there = []
                    if attempt >= Self.attempts { throw SyncTransportError.offline(after: nil) }
                case .notAuthenticated: throw SyncTransportError.blocked("Entra en iCloud en los Ajustes de este aparato")
                case .quotaExceeded: throw SyncTransportError.blocked("No queda espacio en iCloud")
                case .managedAccountRestricted, .permissionFailure, .missingEntitlement, .badContainer: throw SyncTransportError.blocked("iCloud no permite usar Deep Work en este aparato")
                case .incompatibleVersion: throw SyncTransportError.blocked("Actualiza Deep Work")
                case .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy, .serverResponseLost, .batchRequestFailed, .accountTemporarilyUnavailable:
                    let wait = (error as NSError).userInfo[CKErrorRetryAfterKey] as? TimeInterval
                    if attempt >= Self.attempts || (wait ?? 0) > Self.longestWait { throw SyncTransportError.offline(after: wait) }
                    await sleep(wait ?? TimeInterval(attempt))
                default: throw SyncTransportError.offline(after: nil)
                }
            }
        }
    }
    private static func code(_ error: Error) -> CKError.Code? { (error as? CKError)?.code }
}
