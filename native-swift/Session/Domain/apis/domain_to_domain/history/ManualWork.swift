import Foundation

public struct ManualWork: Sendable {
    public let id: String, start: String, end: String, kind: String, objective: String
    public let elapsedMs: Double
    /// The block it was planned as, when it was one: linked from the start, so Calendar never gets a second event for it.
    public let calendar: CalendarSyncFields?
    public init(id: String, start: String, end: String, kind: String, objective: String, elapsedMs: Double, calendar: CalendarSyncFields? = nil) {
        self.id = id; self.start = start; self.end = end; self.kind = kind
        self.objective = objective; self.elapsedMs = elapsedMs; self.calendar = calendar
    }
}
public enum ManualWorkFailure: LocalizedError {
    case invalid, overlap, conflict
    public var errorDescription: String? {
        switch self {
        case .invalid: return "Revisa título, tipo, intervalo pasado (hasta 24 h) y tiempo efectivo positivo, no mayor que el intervalo."
        case .overlap: return "Este intervalo solapa trabajo registrado o una sesión activa. Revisa o edita ese trabajo antes de registrar otro."
        case .conflict: return "Este identificador ya corresponde a otro registro. Reabre el registro para editarlo."
        }
    }
}

public protocol SessionManualWorkStorage: SessionHistoryStorage {
    func commitManual(_ archive: SessionsArchive, mutation: SessionHistoryMutation, expectedArchive: SessionsArchive) throws
}
