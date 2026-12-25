import Foundation

/// What is kept aside of what is being written down, for when the app dies or cannot save, and how to take back what the lock screen says.
public struct JottedShelf {
    /// Typed in the sheet, or said to the control: each in its place, or one would be written over the other.
    public enum Place: String, CaseIterable, Sendable { case typing = "apuntando", saying = "dictando" }
    private static let back = "apuntado-ahora"
    private let store: UserDefaults?
    public init(_ store: UserDefaults?) { self.store = store }

    /// nil, or nothing in it: that place is empty.
    public func keep(_ session: CaptureSession?, _ place: Place) {
        guard let session, !session.isEmpty, let data = try? JSONEncoder().encode(session) else { return store?.removeObject(forKey: place.rawValue) ?? () }
        store?.set(data, forKey: place.rawValue)
    }
    /// What was left there. Only looked at.
    public func left(_ place: Place) -> CaptureSession? {
        store?.data(forKey: place.rawValue).flatMap { try? JSONDecoder().decode(CaptureSession.self, from: $0) }.flatMap { $0.isEmpty ? nil : $0 }
    }
    /// What was left there, to be written down now. It goes to the sheet's place, and only there: in two, what could not be saved now would be written
    /// down twice later.
    public func take(_ place: Place) -> CaptureSession? {
        guard let one = left(place) else { return nil }
        if place != .typing { keep(one, .typing); keep(nil, place) }
        return one
    }
    /// What the card says now. nil: something that is not «apuntado» (listening, or that it could not).
    public func says(_ undo: JottedUndo?) {
        guard let undo, let data = try? JSONEncoder().encode(undo) else { return store?.removeObject(forKey: Self.back) ?? () }
        store?.set(data, forKey: Self.back)
    }
    /// How what the card says is taken back.
    public var undo: JottedUndo? { store?.data(forKey: Self.back).flatMap { try? JSONDecoder().decode(JottedUndo.self, from: $0) } }
}
