import AppKit

/// No menu bar item (the notch carries the timer): only the completion sound and keeping the Mac from napping the app
/// while a session runs.
public final class SessionFeedbackSurface: ShellStatusSurface {
    private var activity: NSObjectProtocol?
    private var lastPhase = "ready"
    private let completionFeedback: Bool
    public init(completionFeedback: Bool = true) { self.completionFeedback = completionFeedback }
    public func update(_ presentation: ShellPresentation) {
        if completionFeedback && lastPhase == "running" && presentation.phase == "finished" && presentation.mode != "stopwatch" {
            NSSound(named: "Glass")?.play()
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        }
        lastPhase = presentation.phase
        if presentation.phase == "running", activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Sesión de concentración")
        } else if presentation.phase != "running", let token = activity {
            ProcessInfo.processInfo.endActivity(token); activity = nil
        }
    }
    public func stop() {
        if let token = activity { ProcessInfo.processInfo.endActivity(token); activity = nil }
    }
    deinit { stop() }
}
