import Foundation
import CloudKit
@testable import SyncAdapter
import SyncDomain

/// The server: a zone, numbered changes in pages, and the errors it is told to give.
@MainActor final class ShelfFake: CloudShelf {
    var zone = false, records: [CKRecord.ID: (at: Int, record: CKRecord)] = [:], gone: [(at: Int, id: CKRecord.ID, type: String)] = [], clock = 0
    /// Answers in turn, before doing anything; nil lets that call through.
    var errors: [CKError?] = [], recordErrors: [String: CKError] = [:]
    var calls: [String] = [], subscriptions: [CKSubscription] = [], expired = false, page = 3
    private func step(_ name: String) throws {
        calls.append(name)
        if name != "zone", !zone { throw CKError(.zoneNotFound) }
        if !errors.isEmpty, let error = errors.removeFirst() { throw error }
    }
    func createZone(_ zone: CKRecordZone) async throws { calls.append("zone"); self.zone = true }
    func modify(save: [CKRecord], delete: [CKRecord.ID], policy: CKModifyRecordsOperation.RecordSavePolicy) async throws
        -> (saved: [CKRecord.ID: Result<Void, Error>], deleted: [CKRecord.ID: Result<Void, Error>]) {
        try step("modify \(save.count) \(delete.count)")
        var saved: [CKRecord.ID: Result<Void, Error>] = [:], deleted: [CKRecord.ID: Result<Void, Error>] = [:]
        for record in save {
            if let error = recordErrors.removeValue(forKey: record.recordID.recordName) { saved[record.recordID] = .failure(error); continue }
            if policy == .ifServerRecordUnchanged, records[record.recordID] != nil { saved[record.recordID] = .failure(CKError(.serverRecordChanged)); continue }
            clock += 1; records[record.recordID] = (clock, record); saved[record.recordID] = .success(())
        }
        for id in delete {
            guard let old = records.removeValue(forKey: id) else { deleted[id] = .failure(CKError(.unknownItem)); continue }
            clock += 1; gone.append((clock, id, old.record.recordType)); deleted[id] = .success(())
        }
        return (saved, deleted)
    }
    func record(_ id: CKRecord.ID) async throws -> CKRecord {
        try step("record"); guard let found = records[id] else { throw CKError(.unknownItem) }; return found.record
    }
    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> CloudPage {
        try step("changes")
        if token != nil, expired { expired = false; throw CKError(.changeTokenExpired) }
        let from = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let all = (records.values.map(\.at) + gone.map(\.at)).filter { $0 > from }.sorted(), upTo = all.prefix(page).last ?? clock
        return CloudPage(records: records.values.filter { $0.at > from && $0.at <= upTo }.map { .success($0.record) }, deleted: gone.filter { $0.at > from && $0.at <= upTo }.map { ($0.id, $0.type) },
                         token: Data(String(upTo).utf8), more: all.count > page)
    }
    func subscribe(_ subscription: CKSubscription) async throws { try step("subscribe"); subscriptions.append(subscription) }
}

private func failure(_ code: CKError.Code, after: TimeInterval? = nil) -> CKError {
    CKError(_nsError: NSError(domain: CKErrorDomain, code: code.rawValue, userInfo: after.map { [CKErrorRetryAfterKey: $0] } ?? [:]))
}
@MainActor private func raised(_ work: () async throws -> Void) async -> SyncTransportError? { do { try await work(); return nil } catch { return error as? SyncTransportError } }

@MainActor private final class Mac: SyncHost {
    var unready: String?, tasks: [String: SyncTask] = [:]
    func picture() -> SyncPicture { SyncPicture(days: SyncSpan(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 9)), tasks: tasks.values.sorted { $0.id < $1.id }) }
    func task(_ id: String) -> SyncTask? { tasks[id] }
    func block(_ id: String, near: Date?) -> SyncBlock? { nil }
    func work() -> SyncWork? { nil }
    func perform(_ step: SyncStep) async -> SyncResult { if case let .createTask(id, title, due, _) = step.op { tasks[id] = SyncTask(id: id, title: title, due: due) }; return .done }
}
private final class Slate: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

@MainActor func cloudChecks(_ checks: Checks) async throws {
    let shelf = ShelfFake(); var waits: [TimeInterval] = []
    let cloud = CloudSyncTransport(shelf: shelf, sleep: { waits.append($0) })
    func parcel(_ n: Int) -> SyncParcel { SyncParcel(id: "o\(n)", data: Data("orden \(n)".utf8)) }

    try await checks.check("no photo yet is nil, and the zone is made on the way", try await cloud.photo() == nil && shelf.calls.first == "zone")
    try await cloud.publish(Data("una".utf8)); try await cloud.publish(Data("dos".utf8))
    try await checks.check("the photo is replaced", try await cloud.photo() == Data("dos".utf8) && shelf.records.count == 1)
    try await cloud.send((0..<7).map(parcel))
    var batch = try await cloud.orders(since: nil)
    try await checks.check("all the orders, page after page, without the photo", batch.complete && Set(batch.parcels.map(\.id)) == Set((0..<7).map { "o\($0)" }) && batch.parcels.allSatisfy { $0.data == Data("orden \($0.id.dropFirst())".utf8) })
    let place = batch.token
    try await cloud.remove(["o1", "nadie"]); try await cloud.send([parcel(7)]); batch = try await cloud.orders(since: place)
    try await checks.check("only what is new since the token", !batch.complete && batch.parcels.map(\.id) == ["o7"] && batch.removed == ["o1"])
    let calls = shelf.calls.count; try await cloud.send([parcel(0), parcel(7)])
    try await checks.check("what is there is not sent on every sync", shelf.calls.count == calls)
    let reopened = CloudSyncTransport(shelf: shelf, sleep: { waits.append($0) }); try await reopened.send([parcel(0), parcel(8)])
    try await checks.check("after reopening, an order already there is the same one", shelf.records.keys.filter { $0.recordName == "o0" }.count == 1 && shelf.records.keys.contains { $0.recordName == "o8" })
    shelf.expired = true; batch = try await cloud.orders(since: batch.token)
    try await checks.check("an expired token reads everything again", batch.complete && batch.parcels.count == 8)

    // Failures.
    shelf.errors = [failure(.requestRateLimited, after: 2), failure(.networkFailure), nil]
    try await cloud.publish(Data("tres".utf8))
    try await checks.check("waits what iCloud says and tries again", waits == [2, 2])
    let long = failure(.serviceUnavailable, after: 600)
    shelf.errors = [long]; let busy = await raised { try await cloud.publish(Data()) }
    try await checks.check("a long wait is for later, and says how long", busy == .offline(after: 600) && waits.count == 2)
    shelf.errors = [failure(.networkFailure), failure(.networkFailure), failure(.networkFailure)]
    let down = await raised { _ = try await cloud.photo() }
    try await checks.check("three tries and no more", down == .offline(after: nil) && shelf.errors.isEmpty)
    shelf.errors = [failure(.notAuthenticated)]; let out = await raised { _ = try await cloud.photo() }
    shelf.errors = [failure(.quotaExceeded)]; let full = await raised { try await cloud.publish(Data()) }
    try await checks.check("what only Ángel can fix is said at once", out == .blocked("Entra en iCloud en los Ajustes de este aparato") && full == .blocked("No queda espacio en iCloud"))
    shelf.recordErrors = ["o21": failure(.serverRejectedRequest)]
    let half = await raised { try await cloud.send((20..<23).map(parcel)) }; try await cloud.send((20..<23).map(parcel))
    try await checks.check("part of a batch refused: only that part goes again", half != nil && shelf.calls.last == "modify 1 0" && (20..<23).allSatisfy { n in shelf.records.keys.contains { $0.recordName == "o\(n)" } })
    try await cloud.send((100..<550).map(parcel))
    try await checks.check("many go in batches", shelf.calls.suffix(3) == ["modify 200 0", "modify 200 0", "modify 50 0"])
    shelf.zone = false; shelf.records = [:]; shelf.gone = []
    try await checks.check("a zone deleted from Settings is made again", try await cloud.orders(since: nil).parcels.isEmpty && shelf.zone)
    try await cloud.send([parcel(0)])
    try await checks.check("and its orders go up again", shelf.records.count == 1)
    var noise = SystemRandomNumberGenerator(); let big = Data((0..<1_000_000).map { _ in UInt8.random(in: 0...255, using: &noise) })
    let heavy = await raised { try await cloud.publish(big) }
    try await checks.check("a photo that does not fit is said, not cut", heavy == .blocked("Hay demasiadas tareas para enviarlas al iPhone"))
    try await cloud.subscribe(as: "mac"); let subscription = shelf.subscriptions.first as? CKRecordZoneSubscription
    try await checks.check("pushes are silent", subscription?.notificationInfo?.shouldSendContentAvailable == true && subscription?.notificationInfo?.alertBody == nil && subscription?.zoneID.zoneName == "DeepWork")
    try await checks.check("someone else's push is not ours", !CloudSyncTransport.isSync(["aps": ["alert": "x"]]))

    // Both ends over it.
    let server = ShelfFake(), mac = Mac(), phone = try SyncClient(transport: CloudSyncTransport(shelf: server, sleep: { _ in }), queue: Slate(), photo: Slate())
    let desk = try SyncDesk(transports: ["icloud": CloudSyncTransport(shelf: server, sleep: { _ in })], store: Slate(), host: mac)
    for n in 0..<30 {
        try phone.perform([.createTask(id: "t\(n)", title: "Tarea \(n)", due: nil)])
        if n % 3 == 0 { server.errors = [failure(.networkFailure), nil, failure(.zoneBusy, after: 1), failure(.serverResponseLost)] }
        await phone.sync(); if n % 4 == 0 { server.expired = true; await desk.sync() }
    }
    server.errors = []
    for _ in 0..<3 { await phone.sync(); await desk.sync() }; await phone.sync()
    try await checks.check("phone and Mac end alike over a CloudKit that fails", mac.tasks.count == 30 && phone.pending.isEmpty && phone.picture == mac.picture() && server.records.count == 1)
}
