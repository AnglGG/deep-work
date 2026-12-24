import AppKit
import Sessions
import Infrastructure
@testable import AppShell

func systemActionsChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("system-menu"); try seed(directory)
    let owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: Clock())
    let host = try ShellHost(commands: owner, reading: owner, clock: Clock(),
        content: ShellContent(view: NSView()),
        factories: ShellAdapterFactories(pulse: { Pulse() }))
    var providersCalled = 0
    let adapter = ShellSystemActions(host: host, window: { nil }, directory: directory,
        terminate: { providersCalled += 1 })
    for action in [ShellAction.about, .revealData, .quit] {
        try checks.expect("System menu adapter protects hidden fixture action " + String(describing: action), try adapter.handle(action))
    }
    try checks.expect("System adapter does not consume domain actions", try !adapter.handle(.undo))
    try checks.expect("Protected system adapter never opens panels, invokes providers or terminates", providersCalled == 0 && !NSApp.isActive && NSApp.windows.allSatisfy { !$0.isVisible })

    // ⌘Q while AppKit does not let the app go (a sheet is open): it is asked and nothing has stopped.
    let surface = Surface(), clock = Clock(), pulse = Pulse()
    let live = try ShellHost(commands: owner, reading: owner, clock: clock, content: ShellContent(view: NSView()),
        factories: ShellAdapterFactories(pulse: { pulse }, surfaces: { _ in [surface] }))
    live.start(); defer { live.stop() }
    live.perform(.toggle)
    var asked = 0
    let quit = ShellSystemActions(host: live, window: { nil }, directory: directory, presentationAllowed: true, terminate: { asked += 1 })
    _ = try quit.handle(.quit)
    try checks.expect("⌘Q refused by AppKit leaves the app as it was: the session goes on, with its clock and its notch",
        asked == 1 && owner.snapshot().active?.phase == "running" && !surface.stopped && pulse.callback != nil)
}
