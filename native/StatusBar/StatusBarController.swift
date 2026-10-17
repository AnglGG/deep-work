import AppKit

@MainActor
final class StatusBarController: NSObject {
    let item: NSStatusItem
    private var lastPhase = "ready"
    private var activity: NSObjectProtocol?
    private let completionFeedbackAllowed: Bool
    private let onShowWindow: () -> Void

    init(visible: Bool, completionFeedbackAllowed: Bool, onShowWindow: @escaping () -> Void) {
        self.completionFeedbackAllowed = completionFeedbackAllowed
        self.onShowWindow = onShowWindow
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.isVisible = visible
        item.button?.title = "◒"
        item.button?.toolTip = "Deep Work"
        item.button?.target = self
        item.button?.action = #selector(showWindow)
        item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    }

    @objc private func showWindow() {
        onShowWindow()
    }

    func update(_ info: [String: Any]) {
        item.button?.title = info["text"] as? String ?? "◒"
        item.button?.toolTip = info["tooltip"] as? String ?? "Deep Work"
        let running = info["running"] as? Bool ?? false
        let phase = info["phase"] as? String ?? "ready"
        if lastPhase == "running" && phase == "review" && completionFeedbackAllowed {
            NSSound(named: "Glass")?.play()
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        }
        lastPhase = phase
        if running && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep], reason: "Sesión de concentración")
        }
        if !running, let token = activity {
            ProcessInfo.processInfo.endActivity(token)
            activity = nil
        }
    }
}
