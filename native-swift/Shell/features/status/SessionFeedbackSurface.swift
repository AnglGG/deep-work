import AppKit

/// No menu bar item (the notch carries the timer): only the completion sound and keeping the Mac from napping the app
/// while a session runs.
public final class SessionFeedbackSurface: ShellStatusSurface {
    private var activity: NSObjectProtocol?
    private var lastPhase = "ready", lastOvertime = false
    private let completionFeedback: Bool
    public init(completionFeedback: Bool = true) { self.completionFeedback = completionFeedback }
    public func update(_ presentation: ShellPresentation) {
        // The target is reached: a timer that ends there, or one that goes on into overtime.
        let reached = (lastPhase == "running" && presentation.phase == "finished" && presentation.mode != "stopwatch")
            || (lastPhase == "running" && !lastOvertime && presentation.overtime)
        if completionFeedback && reached {
            NSSound(named: "Glass")?.play()
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        }
        lastPhase = presentation.phase; lastOvertime = presentation.overtime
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
