import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions
@testable import SoundUI

@MainActor func activeMusicChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    for (kind, mode) in [("deep", "timer"), ("shallow", "stopwatch")] { for width in [420, 490, 560] {
        let clock = Clock(), engine = Engine(), pulse = Pulse()
        let name = "\(kind)-\(width)"
        let runtime = try NativeRuntime(directory: root.appendingPathComponent(name), clock: clock, service: CalendarServiceFake())
        try runtime.commands.configure(SessionConfiguration(minutes: 30, mode: mode, kind: kind))
        let app = try DesktopApplication(runtime: runtime, clock: clock, engine: engine,
            factories: ShellAdapterFactories(pulse: { pulse }))
        let host = ShellWindowController(host: app.shell, size: NSSize(width: width, height: width + 100))
        defer { app.shell.stop() }
        try app.start(); app.shell.chooseAppearance(kind == "deep" ? .dark : .light); app.session.beginSession()
        let sessionID = runtime.sessions.snapshot().active?.id
        let music = find("♪ Música      ⌄", in: app.shell.view)!
        app.shell.view.layoutSubtreeIfNeeded()
        let point = music.convert(NSPoint(x: music.bounds.midX, y: music.bounds.midY), to: app.shell.view.superview)
        try check(kind + " running Music trigger receives clicks", app.shell.view.hitTest(point) === music)
        music.performClick(nil)
        let panel = app.soundPanel
        engine.snapshot.playlist = ["abcdefghijk"]
        panel.choices[4].performClick(nil)
        engine.snapshot.trackID = "abcdefghijk"; app.sound.refresh()
        try check(name + " fixture confirms playing YouTube", engine.snapshot.playing)
        panel.addToggle.performClick(nil)
        try check(name + " editor is visible after opening", panel.content.visibleRect.contains(panel.editor.frame))
        panel.editor.stringValue = "https://youtube.com/watch?v=abcdefghijk"
        host.window.makeFirstResponder(panel.editor)
        panel.viewport.contentView.scroll(to: .zero)
        clock.now += 2000; pulse.action?()
        app.shell.view.layoutSubtreeIfNeeded()
        try check(name + " playback refresh preserves manual panel scroll", panel.viewport.contentView.bounds.origin == .zero)
        try check(kind + " timer preserves YouTube draft and panel", panel.editor.stringValue.contains("abcdefghijk") && app.shell.view.soundPresented)
        let count = app.sound.snapshot.library.count
        let oldSource = engine.snapshot.sourceURL, wasPlaying = engine.snapshot.playing
        panel.add.performClick(nil)
        try check(kind + " adds YouTube during active session", app.sound.snapshot.library.count == count + 1)
        try check(name + " adding preserves current audio", engine.snapshot.sourceURL == oldSource && engine.snapshot.playing == wasPlaying)
        try check(name + " saved entry is visible and focused", panel.content.visibleRect.contains(panel.scroll.frame)
            && host.window.firstResponder === panel.libraryRows["video:abcdefghijk"]!.select
            && panel.rows.visibleRect.contains(panel.libraryRows["video:abcdefghijk"]!.frame))
        engine.snapshot.playlist = ["abcdefghijk"]
        panel.libraryRows["video:abcdefghijk"]!.select.performClick(nil)
        try check(kind + " selects YouTube during active session", app.sound.snapshot.youtubeURL.contains("abcdefghijk"))
        try check(kind + " music leaves session running and identity intact", runtime.sessions.snapshot().active?.id == sessionID
            && runtime.sessions.snapshot().active?.phase == "running" && runtime.sessions.snapshot().elapsedMs >= 2000)
        app.shell.view.layoutSubtreeIfNeeded()
        let row = panel.libraryRows["video:abcdefghijk"]!
        try check(name + " selected row stays fully visible after refresh: \(panel.rows.visibleRect) / \(row.frame) clip \(panel.scroll.contentView.bounds) outer \(panel.content.visibleRect) scroll \(panel.scroll.frame)", panel.rows.visibleRect.contains(row.frame))
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-running-youtube.png"))
        panel.cancelOperation(nil)
        var shows = 0; app.shell.onShow = { shows += 1 }
        app.shell.perform(.musicLibrary); app.shell.perform(.musicLibrary)
        try check(name + " notch library opens idempotently without pausing", shows == 2 && app.shell.view.soundPresented
            && runtime.sessions.snapshot().active?.phase == "running" && host.window.firstResponder === panel.addToggle)
        try check(name + " notch receives saved sources", app.shell.soundPresentation.youtube.contains { $0.id == "video:abcdefghijk" })
        let first = app.sound.snapshot.library.first!
        app.shell.perform(.youtubeSource(first.id))
        try check(name + " notch switches source without stopping session", app.sound.snapshot.youtubeURL == first.url
            && runtime.sessions.snapshot().active?.id == sessionID && runtime.sessions.snapshot().active?.phase == "running")
        app.shell.perform(.source("white")); engine.snapshot.sourceURL = ""
        app.shell.perform(.youtubeSource(first.id))
        try check(name + " notch switches from noise to playing YouTube", engine.snapshot.playing
            && app.sound.snapshot.sound == .youtube && runtime.sessions.snapshot().active?.phase == "running")
        try runtime.commands.pause()
        app.shell.perform(.youtubeSource("video:abcdefghijk"))
        try check(name + " notch selection preserves session and audio pause", runtime.sessions.snapshot().active?.phase == "paused"
            && !engine.snapshot.playing && app.shell.soundPresentation.youtubeID == "video:abcdefghijk")
        let before = engine.sent.count
        app.shell.perform(.youtubeSource("deleted-item"))
        try check(name + " stale menu entry never changes playback", engine.sent.count == before)
        panel.cancelOperation(nil); app.shell.view.modalContent = { app.calendar }
        app.shell.perform(.musicLibrary)
        try check(name + " open Calendar editor prevents music overlay", !app.shell.view.soundPresented)
        try check(kind + " active music verification stays hidden", !host.window.isVisible && !NSApp.isActive)
    }}
}
