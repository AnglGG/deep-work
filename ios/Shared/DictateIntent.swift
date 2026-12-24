import AppIntents
import Foundation

/// One button, and it listens: no app to open and nothing to press at the end. Pressed again, it ends there.
struct DictateIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Apuntar hablando"
    static let description = IntentDescription("Escucha, y cuando callas queda apuntado. Varias cosas seguidas son varias.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    /// In front only the first time, to ask for the microphone: iOS does not let it be asked from the back.
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    func perform() async throws -> some IntentResult {
        if await !Place.canListen(false) { try await continueInForeground(alwaysConfirm: false); _ = await Place.canListen(true) }
        await Place.listenAndWrite()
        return .result()
    }
}
