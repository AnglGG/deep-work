import AppKit

/// Pure rule: when to ask "¿Qué estás haciendo?" while the user works in T3 without a session.
/// Only counts time with the target app frontmost and no session; never blocks or takes focus.
struct WorkNudgePolicy {
    var targetBundle = "com.t3tools.t3code"
    var firstAfter: TimeInterval = 5 * 60
    var repeatAfter: TimeInterval = 15 * 60
    var visibleFor: TimeInterval = 45
    var snoozeFor: TimeInterval = 60 * 60
    /// A gap longer than this (sleep, stalled timer) counts as zero usage, not a capped amount.
    var maxStep: TimeInterval = 60
    private(set) var usage: TimeInterval = 0
    private(set) var nudged = false
    private(set) var shownAt: Date?
    private(set) var snoozedUntil: Date?
    private var lastTick: Date?

    mutating func tick(now: Date, frontmost: String?, sessionActive: Bool) -> Bool {
        let raw = lastTick.map { now.timeIntervalSince($0) } ?? 0
        let step = raw > 0 && raw <= maxStep ? raw : 0
        lastTick = now
        if sessionActive { usage = 0; nudged = false; shownAt = nil; return false }
        if let until = snoozedUntil {
            if now < until { usage = 0; return false }
            snoozedUntil = nil
        }
        if let shown = shownAt {
            if now.timeIntervalSince(shown) < visibleFor { return true }
            shownAt = nil
        }
        guard frontmost == targetBundle else { return false }
        usage += step
        guard usage >= (nudged ? repeatAfter : firstAfter) else { return false }
        usage = 0; nudged = true; shownAt = now
        return true
    }

    /// "No es trabajo": hide now and stay quiet for `snoozeFor`.
    mutating func snooze(now: Date) { shownAt = nil; usage = 0; snoozedUntil = now.addingTimeInterval(snoozeFor) }
    /// The user opened Deep Work from the nudge: hide it; the normal repeat applies if no session starts.
    mutating func dismiss() { shownAt = nil; usage = 0 }
}

/// Drives the policy with a coarse timer. Reads the frontmost app passively; no activation or input.
final class WorkNudgeMonitor {
    var policy = WorkNudgePolicy()
    private let now: () -> Date
    private let frontmost: () -> String?
    private var timer: Timer?
    private(set) var visible = false
    var changed: (Bool) -> Void = { _ in }
    var sessionActive = false

    init(now: @escaping () -> Date = Date.init,
         frontmost: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }) {
        self.now = now; self.frontmost = frontmost
    }
    func start(interval: TimeInterval = 15) {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.evaluate() }
        timer.tolerance = interval / 3
        RunLoop.main.add(timer, forMode: .common); self.timer = timer
        evaluate()
    }
    func stop() { timer?.invalidate(); timer = nil }
    func evaluate() { publish(policy.tick(now: now(), frontmost: frontmost(), sessionActive: sessionActive)) }
    func snooze() { policy.snooze(now: now()); publish(false) }
    func dismiss() { policy.dismiss(); publish(false) }
    private func publish(_ value: Bool) {
        guard value != visible else { return }
        visible = value; changed(value)
    }
    deinit { stop() }
}
