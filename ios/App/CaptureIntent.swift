import AppIntents
import PhoneCore

/// «Apuntar en Deep Work»: the action button, Siri and the lock screen's shortcut. It asks, writes it down and says where it went.
struct CaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Apuntar en Deep Work"
    static let description = IntentDescription("Apunta lo que digas. Si dices un día o una hora, va a su sitio.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Qué", requestValueDialog: "¿Qué apunto?") var text: String
    static var parameterSummary: some ParameterSummary { Summary("Apuntar \(\.$text)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let said = try await Capturing.save(Spoken.written(text)) else { throw $text.needsValueError("¿Qué apunto?") }
        return .result(dialog: "\(said)")
    }
}

struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureIntent(), phrases: ["Apuntar en \(.applicationName)", "Apunta en \(.applicationName)", "Apunta algo en \(.applicationName)"],
                    shortTitle: "Apuntar", systemImageName: "square.and.pencil")
    }
    static let shortcutTileColor: ShortcutTileColor = .navy
}
