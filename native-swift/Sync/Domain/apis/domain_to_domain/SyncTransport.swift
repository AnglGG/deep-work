import Foundation

public struct SyncOrderBatch: Sendable {
    public var parcels: [SyncParcel]
    /// Orders whose record is gone: the phone has read their answer.
    public var removed: [String]
    /// Where the next read starts. Keep it only after storing the parcels.
    public var token: Data?
    /// `parcels` are all the orders there are (first read, or the token expired), not only the new ones.
    public var complete: Bool
    public init(parcels: [SyncParcel], removed: [String] = [], token: Data? = nil, complete: Bool) {
        self.parcels = parcels; self.removed = removed; self.token = token; self.complete = complete
    }
}

public enum SyncTransportError: Error, Equatable {
    /// No connection or a busy service; worth trying again, not before `after` seconds if it says so.
    case offline(after: TimeInterval?)
    /// Only Ángel can fix it (no iCloud session, no space). The text is for him.
    case blocked(String)
}

/// A shelf between the two: the phone leaves orders, the Mac leaves one photo. Any call may fail having done its work, be
/// repeated or arrive late; the two ends cope with that, not the transport.
@MainActor public protocol SyncTransport: AnyObject {
    /// Phone: leaves orders. The same id again is the same order.
    func send(_ parcels: [SyncParcel]) async throws
    /// Phone: takes away orders already answered.
    func remove(_ ids: [String]) async throws
    /// Phone: the last photo, or nil when there is none.
    func photo() async throws -> Data?
    /// Mac: replaces the photo.
    func publish(_ photo: Data) async throws
    /// Mac: orders since `token` (nil: all).
    func orders(since token: Data?) async throws -> SyncOrderBatch
}
