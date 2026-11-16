import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions
@testable import SessionUI

@MainActor func desktopChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    for compact in [false, true] {
        let clock = Clock(), service = CalendarServiceFake(), engine = Engine(), pulse = Pulse()
        let runtime = try NativeRuntime(directory: root.appendingPathComponent(compact ? "compact" : "normal"), clock: clock, service: service)
        let app = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
            factories: ShellAdapterFactories(pulse: { pulse }))
        let size = NSSize(width: compact ? 420 : 560, height: compact ? 520 : 660)
        let window = ShellWindowController(host: app.shell, size: size)
        app.shell.renderingAllowed = true
        app.shell.windowVisible = true
        app.shell.applicationActive = true
        engine.confirmed = { runtime.sessions.snapshot().active?.phase == "running" }
        try app.start()
        for dark in [false, true] {
            app.shell.chooseAppearance(dark ? .dark : .light)
            let name = (dark ? "dark" : "light") + (compact ? "-420" : "-560")
            try snapshot(app.shell.view, root.appendingPathComponent(name + "-session.png"))
            app.session.selectDuration(minutes: 25)
            find("Empezar    ⌘ ↵", in: app.session)!.performClick(nil)
            try check("Native start through hosted control", runtime.sessions.snapshot().active?.phase == "running")
            try check("One Shell timer starts", pulse.starts >= 1 && pulse.action != nil)
            clock.now += 65000
            find("Pausar", in: app.session)!.performClick(nil)
            try check("Native pause through hosted control", runtime.sessions.snapshot().active?.phase == "paused")
            find("Terminar", in: app.session)!.performClick(nil)
            try check("Native finish exposes completion toast", find("Editar sesión", in: app.session)?.isHidden == false)
            app.shell.navigate(.history)
            try snapshot(app.shell.view, root.appendingPathComponent(name + "-history.png"))
            try check("Real History fills reserved content", app.history.frame.width == size.width)
            app.shell.navigate(.calendar)
            try snapshot(app.shell.view, root.appendingPathComponent(name + "-calendar.png"))
            try check("Calendar gets full bounds without duplicate margins", app.calendar.frame == app.shell.view.bounds)
            app.shell.navigate(.session)
            find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
            app.shell.view.layoutSubtreeIfNeeded()
            try check("Sound overlay uses full host bounds", app.soundPanel.frame.size == size && app.shell.view.soundPresented)
            try snapshot(app.shell.view, root.appendingPathComponent(name + "-sound.png"))
            let outside = NSPoint(x: 10, y: 100)
            let target = app.shell.view.hitTest(app.shell.view.convert(outside, to: app.shell.view.superview))
            try check("Overlay intercepts exterior hits", target !== app.session && target !== app.calendar && target !== app.history)
            app.soundPanel.cancelOperation(nil)
            try check("Escape closes overlay and restores local focus", !app.shell.view.soundPresented && window.window.firstResponder === find("♪ Música      ⌄", in: app.shell.view))
            app.session.selectDuration(minutes: 1); app.session.beginSession()
            clock.now += 61000; pulse.action?()
            try check("Single pulse turns a timer at its target into overtime", runtime.sessions.snapshot().active?.overtimeFromMs == 60000
                        && runtime.sessions.snapshot().active?.phase == "running")
            find("Pausar", in: app.session)!.performClick(nil); find("Terminar", in: app.session)!.performClick(nil)
            try check("Finishing the overtime shows the completion toast", runtime.sessions.snapshot().active == nil && app.session.completionID != nil)
            clock.now += 9000; pulse.action?()
            try check("Presentation pulse expires toast", app.session.completionID == nil && pulse.action == nil)
        }
        app.shell.stop()
        try check("Hidden fixture never presents a window", !window.window.isVisible)
    }
}
