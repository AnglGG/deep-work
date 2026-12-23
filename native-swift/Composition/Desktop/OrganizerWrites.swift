import Foundation
import TasksDomain

/// One step «Deshacer» reverts after a task write (⌘K, «+ Añadir tarea»): an engine unit, undone newest first.
enum OrganizerUndoStep: Equatable {
    case unit(String)
}

/// A task asked for: its id and what undoes it from the first moment, and what becomes of it.
struct NewTask {
    let id: String, steps: [OrganizerUndoStep], sent: Task<(OrganizerWriteResult, [OrganizerUndoStep], String), Never>
    var value: (OrganizerWriteResult, [OrganizerUndoStep], String) { get async { await sent.value } }
}

/// What became of one write in its origin.
enum OrganizerWriteResult: Equatable {
    case applied
    /// Left for the engine to finish on its own (offline, a retry under way); `on` names the origin.
    case waiting(on: String)
    case failed(String)
}

/// Task writes confirmed through the engine, reported as one result with the units «Deshacer» takes back.
extension DesktopOrganizer {
    func confirm(_ unit: TaskWriteUnit, _ task: TaskItem) async -> (OrganizerWriteResult, [OrganizerUndoStep]) {
        await confirm(unit, source: OrganizerText.source(task))
    }

    /// One engine unit and how it ended.
    func confirm(_ unit: TaskWriteUnit, source: String) async -> (OrganizerWriteResult, [OrganizerUndoStep]) {
        guard let stored = await tasks.confirm(unit) else { return (.failed("No se guardó en \(source)."), []) }
        let steps: [OrganizerUndoStep] = [.unit(stored.id)]
        switch stored.status {
        case .applied: return (.applied, steps)
        case .pending, .partial, .waiting: return (.waiting(on: source), steps)
        case .conflict: return (.failed("Cambió en \(source); revisa la tarea."), steps)
        case .expired: return (.failed("La hora ya pasó; no se envió."), steps)
        case .uncertain, .unconfirmed: return (.failed("No se sabe si llegó a \(source); revisa Estados."), steps)
        default:
            let gone = stored.writes.contains { if case let .failed(message) = $0.state { message == "deleted" } else { false } }
            return (.failed(gone ? "Ya no existe en \(source)." : "No se guardó en \(source)."), steps)
        }
    }

    /// Applied, or left for the engine to finish on its own («a medias»).
    static func reached(_ result: OrganizerWriteResult) -> Bool {
        switch result {
        case .applied, .waiting: true
        case .failed: false
        }
    }
}
