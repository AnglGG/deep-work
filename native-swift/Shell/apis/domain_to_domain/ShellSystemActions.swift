import AppKit

// Explicit boundary for user-requested system UI. No default personal path or file writer.
public final class ShellSystemActions {
    private weak var host: ShellHost?
    private let window: () -> NSWindow?
    private let directory: URL
    private let presentationAllowed: Bool
    private let terminate: () -> Void
    public init(host: ShellHost, window: @escaping () -> NSWindow?, directory: URL,
                presentationAllowed: Bool = false, terminate: @escaping () -> Void = { NSApp.terminate(nil) }) {
        self.host = host; self.window = window; self.directory = directory
        self.presentationAllowed = presentationAllowed; self.terminate = terminate
    }
    @discardableResult public func handle(_ action: ShellAction) throws -> Bool {
        switch action {
        case .about, .revealData, .quit: break
        default: return false
        }
        guard presentationAllowed else { return true }
        switch action {
        case .about:
            show(title: "Deep Work", text: "Sesiones de trabajo profundo con registro local.\n⌘ ↵ para empezar, pausar o continuar.\n\nTus datos permanecen en este Mac.")
        case .revealData: NSWorkspace.shared.open(directory)
        // Only asks: AppKit may not let it (a sheet is open). What stops the app is its answer, `applicationShouldTerminate`.
        case .quit: terminate()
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
