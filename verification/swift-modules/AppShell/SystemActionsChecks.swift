import AppKit
import Sessions
import Infrastructure
@testable import AppShell

func systemActionsChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("system-menu"); try seed(directory)
    let owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: Clock())
    let host = try ShellHost(commands: owner, reading: owner, clock: Clock(),
        appearance: makeShellAppearanceStorage(directory: directory),
        slots: ShellSlots(session: ShellContent(view: NSView()), history: ShellContent(view: NSView()),
            calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
        factories: ShellAdapterFactories(pulse: { Pulse() }))
    var providersCalled = 0
    let adapter = ShellSystemActions(host: host, window: { nil }, directory: directory,
        exportHistory: { providersCalled += 1; return Data() },
        musicCredits: { providersCalled += 1; return "" }, terminate: { providersCalled += 1 })
    for action in [ShellAction.about, .credits, .exportHistory, .revealData, .quit] {
        try checks.expect("System menu adapter protects hidden fixture action " + String(describing: action), try adapter.handle(action))
    }
    try checks.expect("System adapter does not consume domain actions", try !adapter.handle(.sound))
    try checks.expect("Protected system adapter never opens panels, invokes providers or terminates", providersCalled == 0 && !NSApp.isActive && NSApp.windows.allSatisfy { !$0.isVisible })
}
