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

    func update(_ info: NativeStatus) {
        if item.button?.title != info.text { item.button?.title = info.text }
        if item.button?.toolTip != info.tooltip { item.button?.toolTip = info.tooltip }
        let running = info.running
        let phase = info.phase
        if lastPhase == "running" && phase == "finished" && info.mode != "stopwatch" && completionFeedbackAllowed {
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
