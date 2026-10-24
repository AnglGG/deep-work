import AppKit

public final class SystemStatusSurface: NSObject, ShellStatusSurface {
    private var item: NSStatusItem?
    private var activity: NSObjectProtocol?
    private var lastPhase = "ready"
    private let completionFeedback: Bool
    private let show: () -> Void
    public init(completionFeedback: Bool = true, show: @escaping () -> Void) {
        self.completionFeedback = completionFeedback; self.show = show; super.init()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    }
    @objc private func clicked() { show() }
    public func update(_ presentation: ShellPresentation) {
        if completionFeedback && lastPhase == "running" && presentation.phase == "finished" && presentation.mode != "stopwatch" {
            NSSound(named: "Glass")?.play()
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        }
        lastPhase = presentation.phase
        if item?.button?.title != presentation.statusTitle { item?.button?.title = presentation.statusTitle }
        if item?.button?.toolTip != presentation.tooltip { item?.button?.toolTip = presentation.tooltip }
        if presentation.phase == "running", activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Sesión de concentración")
        } else if presentation.phase != "running", let token = activity {
            ProcessInfo.processInfo.endActivity(token); activity = nil
        }
    }
    public func stop() {
        if let item { NSStatusBar.system.removeStatusItem(item); self.item = nil }
        if let token = activity { ProcessInfo.processInfo.endActivity(token); activity = nil }
    }
    deinit { stop() }
}
