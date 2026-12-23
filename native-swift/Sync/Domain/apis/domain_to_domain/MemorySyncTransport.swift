import Foundation

/// Both ends in one process, with the failures a network has. For tests, previews and the phone's demo.
@MainActor public final class MemorySyncTransport: SyncTransport {
    public enum Fault: Sendable {
        case none
        /// Nothing happened and the caller knows.
        case lost
        /// It happened and the caller was told it failed.
        case answerLost
        /// Only a part of the orders arrived.
        case partial
    }
    /// Asked before every call.
    public var fault: () -> Fault = { .none }
    /// Reorders and repeats the orders of a read.
    public var disorder: ([SyncParcel]) -> [SyncParcel] = { $0 }
    /// The server forgot the Mac's place: its next read brings everything.
    public var expireToken = false
    public private(set) var parcels: [String: (at: Int, parcel: SyncParcel)] = [:]
    private var removals: [(at: Int, id: String)] = [], clock = 0, current: Data?
    public init() {}

    private func meet(_ work: () -> Void, partial: (() -> Void)? = nil) throws {
        switch fault() {
        case .none: work()
        case .lost: throw SyncTransportError.offline(after: nil)
        case .answerLost: work(); throw SyncTransportError.offline(after: nil)
        case .partial: (partial ?? {})(); throw SyncTransportError.offline(after: nil)
        }
    }
    public func send(_ new: [SyncParcel]) async throws {
        func put(_ list: [SyncParcel]) { for parcel in list where parcels[parcel.id] == nil { clock += 1; parcels[parcel.id] = (clock, parcel) } }
        // The odd ones: a part with holes.
        try meet({ put(new) }, partial: { put(new.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)) })
    }
    public func remove(_ ids: [String]) async throws {
        func take(_ list: [String]) { for id in list where parcels.removeValue(forKey: id) != nil { clock += 1; removals.append((clock, id)) } }
        try meet({ take(ids) }, partial: { take(Array(ids.prefix(1))) })
    }
    public func photo() async throws -> Data? { try meet({}); return current }
    public func publish(_ photo: Data) async throws { try meet { current = photo } }
    public func orders(since token: Data?) async throws -> SyncOrderBatch {
        try meet({})
        let place = expireToken ? nil : token.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
        expireToken = false
        let new = parcels.values.filter { $0.at > place ?? 0 }.sorted { $0.at < $1.at }.map(\.parcel)
        return SyncOrderBatch(parcels: disorder(new), removed: place == nil ? [] : removals.filter { $0.at > place! }.map(\.id),
                              token: Data(String(clock).utf8), complete: place == nil)
    }
}
