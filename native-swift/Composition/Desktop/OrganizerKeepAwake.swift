import Foundation
import AppShell
import PowerAdapter
import PowerUI

/// «Mantener despierto» behind the notch's «Despierto» tab: the controller (IOKit assertions, the lid lock) and what the tab
/// shows. Built only by `DesktopProduction` (checks pass fakes). Each launch starts off: a mode never outlives the app.
/// Resource rule: off, it holds nothing, observes nothing and owns no timer. A timed duration arms one one-shot timer with
/// generous leeway for its end; «Este bloque» ends when the focus block does (`blockRunning(false)`), with no timer.
@MainActor final class OrganizerKeepAwake {
    let controller: KeepAwakeController
    private(set) var on = false
    private(set) var duration: KeepAwakeDuration = .indefinite
    private(set) var until: Date?
    private(set) var displaySleeps = false
    private(set) var blockRunning = false
    private var end: DispatchSourceTimer?
    let now: () -> Date
    /// The tab's content changed (status, limits from the system, the end of a duration).
    var changed: () -> Void = {}

    init(controller: KeepAwakeController = KeepAwakeController(), now: @escaping () -> Date = Date.init) {
        self.controller = controller; self.now = now
        // The controller calls back on the main thread (the lid lock and the IOPS/thermal notices hop there).
        controller.onChange = { [weak self] _ in MainActor.assumeIsolated { self?.changed() } }
    }

    var choices: [KeepAwakeDuration] { KeepAwakeDuration.choices(blockRunning: blockRunning) }

    var content: ShellNotchKeepAwake {
        let status = controller.status
        var failure: String?
        if case .failed(let reason) = status.lidLock { failure = reason }
        let note = KeepAwakeText.note(on: on, decision: status.decision, lidFailure: failure)
        return ShellNotchKeepAwake(on: on, status: KeepAwakeText.status(on: on, duration: duration, until: until),
            durations: choices.map(\.label), selected: choices.firstIndex(of: duration) ?? 0, displaySleeps: displaySleeps,
            note: note.text, noteWarns: note.warning)
    }

    /// The switch: on with the chosen duration, or off.
    func setOn(_ value: Bool) { value ? start(duration) : stop() }

    /// A duration chip: (re)starts with it.
    func choose(_ index: Int) {
        guard choices.indices.contains(index) else { return }
        start(choices[index])
    }

    func setDisplaySleeps(_ value: Bool) {
        displaySleeps = value
        if on { controller.request(mode) }
        changed()
    }

    /// The organizer's focus block started or ended: «Este bloque» is offered only during one and ends with it.
    func blockRunning(_ running: Bool) {
        guard running != blockRunning else { return }
        blockRunning = running
        if !running && duration == .block {
            duration = .indefinite
            if on { stop(); return }
        }
        changed()
    }

    /// Quitting releases everything (the assertion and the lid lock go with the process anyway).
    func stop() {
        end?.cancel(); end = nil; until = nil
        if on { on = false; controller.request(.off) }
        changed()
    }

    private var mode: KeepAwakeMode { displaySleeps ? .displayOff : .awake }

    private func start(_ choice: KeepAwakeDuration) {
        end?.cancel(); end = nil; until = nil
        duration = choice
        if case .minutes(let minutes) = choice {
            let seconds = TimeInterval(minutes * 60)
            until = now().addingTimeInterval(seconds)
            let timer = DispatchSource.makeTimerSource(queue: .main)
            // One shot; ending up to a minute late costs nothing and lets the system coalesce the wakeup.
            timer.schedule(wallDeadline: .now() + seconds, leeway: .seconds(60))
            timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.stop() } }
            timer.resume(); end = timer
        }
        on = true
        controller.request(mode)
        changed()
    }

    /// Checks: the end of a timed duration, without waiting for it.
    func expireForChecks() { if end != nil { stop() } }
}
