import AppIntents
import PhoneCore

/// Pause or go on, without opening the app.
struct PauseBlockIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pausar o seguir el bloque"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        let agenda = try Place.store.update { a in
            if a.running(at: Place.now)?.openPause == nil { a.pause(now: Place.now, Place.calendar) } else { a.resume(now: Place.now, Place.calendar) }
        }
        await BlockActivity.sync(agenda); Place.changed(); await Place.deliver(); await Place.notices()
        return .result()
    }
}
struct FinishBlockIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Terminar el bloque"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        let agenda = try Place.store.update { $0.finish(now: Place.now, Place.calendar) }
        await BlockActivity.sync(agenda); Place.changed(); await Place.deliver(); await Place.notices()
        return .result()
    }
}
/// Opens the app with the field ready.
struct OpenCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Escribir en Deep Work"
    static let description = IntentDescription("Abre Deep Work con el campo listo para escribir.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        Place.shared?.set(true, forKey: "apuntar"); Place.changed()
        return .result()
    }
}
