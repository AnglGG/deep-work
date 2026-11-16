import AppKit
import Sessions
@testable import AppShell

private final class CompletionPreferences: ShellNotchPreferences { var notchEnabled = true }
func completionLifecycleChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("completion-lifecycle"); try seed(directory)
    let clock = Clock(), store = FailingSessions(directory), pulse = Pulse(), preferences = CompletionPreferences()
    let owner = try makeSessions(storage: store, clock: clock)
    var reduced = true
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: preferences, present: { _ in }, makeWindow: { panel }, reduceMotion: { reduced }, watchesScreenCapture: false) { _ in }
    let host = try ShellHost(commands: owner, reading: owner, clock: clock, appearance: makeShellAppearanceStorage(directory: directory),
        slots: ShellSlots(session: ShellContent(view: NSView()), history: ShellContent(view: NSView()), calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
        factories: ShellAdapterFactories(pulse: { pulse }, surfaces: { _ in [surface] }))
    host.start(); defer { host.stop() }
    for mode in ["timer", "stopwatch"] {
        try owner.configure(SessionConfiguration(minutes: 1, mode: mode)); host.perform(.toggle)
        clock.now += 1000; host.perform(.pause); host.perform(.finish)
        let saved = owner.records()
        try checks.expect("Completion briefly confirms committed \(mode)", surface.view.state.presentation.phase == "finished" && surface.view.state.shown)
        clock.now += 7999; pulse.callback?()
        try checks.expect("Confirmation keeps its finite eight-second window \(mode)", surface.view.state.shown)
        clock.now += 2; pulse.callback?()
        try checks.expect("Completed notch disappears without another action \(mode)", !surface.view.state.shown && panel.alphaValue == 0 && !panel.isVisible)
        for _ in 0..<3 { host.update(ShellStatus(phase: "finished", clock: "", objective: "")); surface.view.state.hover(true); surface.view.geometryChanged() }
        try checks.expect("Refresh and hover cannot resurrect stale completion \(mode)", !surface.view.state.shown && owner.records() == saved)
        try owner.undoFinish(recordID: saved[0].id); host.refresh()
        try checks.expect("Undo restores paused notch without stale completion", surface.view.state.shown && surface.view.state.presentation.phase == "paused")
        host.perform(.toggle)
        try checks.expect("New session appears after dismissed completion \(mode)", surface.view.state.shown && surface.view.state.presentation.phase == "running")
        store.fails = true; host.perform(.finish)
        try checks.expect("Failed persistence never shows completion \(mode)", owner.snapshot().active != nil && surface.view.state.presentation.phase == "running")
        store.fails = false; host.perform(.finish); clock.now += 8001; host.pulse()
    }
    try owner.configure(SessionConfiguration(minutes: 1)); host.perform(.toggle)
    clock.now += 60000; host.pulse()
    try checks.expect("A timer at its target goes on as overtime: the clock reads «+0:00»",
                      surface.view.state.presentation.overtime && surface.view.state.presentation.clock == "+0:00" && owner.snapshot().active != nil)
    clock.now += 5000; host.pulse()
    try checks.expect("Overtime counts up past the target", surface.view.state.presentation.clock == "+0:05")
    host.perform(.finish)
    try checks.expect("Finishing the overtime confirms saved record", surface.view.state.presentation.phase == "finished" && owner.snapshot().active == nil)
    preferences.notchEnabled = false; host.refresh()
    try checks.expect("Disabled notch never presents completion", !surface.view.state.shown)
    clock.now += 8001; host.pulse(); preferences.notchEnabled = true; host.refresh()
    try checks.expect("Reenable never resurrects expired completion", !surface.view.state.shown)
    reduced = false; host.perform(.toggle); clock.now += 1000; host.perform(.finish)
    clock.now += 8001; host.pulse()
    RunLoop.current.run(until: Date().addingTimeInterval(NotchTransition.spring.settlingDuration + 0.1))
    try checks.expect("Normal motion also finishes hiding", !surface.view.state.shown && panel.alphaValue == 0 && !panel.isVisible)
    try checks.expect("Lifecycle fixture remains hidden and inactive", !NSApp.isActive && !panel.isVisible)
}
