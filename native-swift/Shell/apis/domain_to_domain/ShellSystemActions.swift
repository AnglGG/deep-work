import AppKit

// Explicit boundary for user-requested system UI. No default personal path or file writer.
public final class ShellSystemActions {
    private weak var host: ShellHost?
    private let window: () -> NSWindow?
    private let directory: URL
    private let presentationAllowed: Bool
    private let exportHistory: () throws -> Data
    private let musicCredits: () throws -> String
    private let terminate: () -> Void
    public init(host: ShellHost, window: @escaping () -> NSWindow?, directory: URL,
                presentationAllowed: Bool = false, exportHistory: @escaping () throws -> Data,
                musicCredits: @escaping () throws -> String, terminate: @escaping () -> Void = { NSApp.terminate(nil) }) {
        self.host = host; self.window = window; self.directory = directory
        self.presentationAllowed = presentationAllowed; self.exportHistory = exportHistory
        self.musicCredits = musicCredits; self.terminate = terminate
    }
    @discardableResult public func handle(_ action: ShellAction) throws -> Bool {
        switch action {
        case .about, .credits, .exportHistory, .revealData, .quit: break
        default: return false
        }
        guard presentationAllowed else { return true }
        switch action {
        case .about:
            show(title: "Deep Work", text: "Sesiones de trabajo profundo con sonido y registro local.\n⌘ ↵ para empezar, pausar o continuar.\n\nTus datos permanecen en este Mac.")
        case .credits: show(title: "Música incluida", text: try musicCredits())
        case .revealData: NSWorkspace.shared.open(directory)
        case .exportHistory:
            guard let window = window() else { return true }
            let data = try exportHistory()
            let panel = NSSavePanel(); panel.nameFieldStringValue = "deep-work-historial.json"
            panel.beginSheetModal(for: window) { [weak host] response in
                guard response == .OK, let url = panel.url else { return }
                do { try data.write(to: url, options: .atomic) }
                catch { host?.notify("No se ha podido exportar el historial. Inténtalo de nuevo."); host?.onError(error) }
            }
        case .quit: if host?.prepareTermination() == true { terminate() }
        default: break
        }
        return true
    }
    private func show(title: String, text: String) {
        guard let window = window() else { return }
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = text
        alert.beginSheetModal(for: window)
    }
}
