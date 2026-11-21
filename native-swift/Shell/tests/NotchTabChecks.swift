import AppKit
@testable import AppShell

/// The open notch with tabs (Bloque, Música, Tareas, Ritmo), the resting panel over a physical notch and «Hecha».
func notchTabChecks(_ root: URL, _ checks: Checks) throws {
    let running = ShellPresentation(phase: "running", clock: "42:10", objective: "Conectar pagos con Stripe", worked: "18 min", mode: "timer", today: "Hoy 2 h 10")
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "Hoy 2 h 10")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready)
    try checks.expect("Without tabs, no session shows nothing over the notch", !state.resting && !state.present)
    state.tabsEnabled = true
    try checks.expect("Tabs on and a physical notch: a resting panel exactly the notch's size, not «shown»",
        state.resting && state.present && !state.shown && state.width == 180 && state.height == 32)
    state.hover(true)
    try checks.expect("Hovering the resting notch opens Música, Tareas and Ritmo (no Bloque), on Tareas",
        state.isOpen && state.tabs == [.music, .tasks, .rhythm] && state.shownTab == .tasks
            && state.width == ShellNotchState.tabsWidth && state.height == 32 + ShellNotchState.tabBarHeight + state.contentHeight + ShellNotchState.margin)
    state.editing = true; state.hover(false)
    try checks.expect("Typing a task keeps the notch open after the pointer leaves", state.isOpen)
    state.editing = false; state.hover(false)
    var bare = state; bare.notchWidth = 0
    try checks.expect("A screen without a physical notch never rests a panel", !bare.resting && !bare.present)
    state.update(running)
    try checks.expect("A session adds Bloque and starts on it", state.tabs == ShellNotchTab.allCases && state.shownTab == .block && !state.resting)

    var opened: [ShellNotchTab] = [], completed: [String] = [], media: [ShellMediaCommand] = [], actions: [ShellAction] = []
    var events = ShellNotchEvents()
    events.opened = { opened.append($0) }; events.complete = { completed.append($0) }; events.media = { media.append($0) }
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded() }
    let cover = NSImage(size: NSSize(width: 108, height: 108), flipped: false) { rect in
        NSGradient(colors: [NSColor(srgbRed: 1, green: 0.85, blue: 0.91, alpha: 1), NSColor(srgbRed: 0.69, green: 0.42, blue: 0.6, alpha: 1)])!.draw(in: rect, angle: -45)
        return true
    }
    var feed = ShellNotchFeed()
    feed.nowPlaying = ShellNowPlaying(title: "Lofi para programar", artist: "Chillhop Music", app: "Spotify", playing: true, duration: 231,
        elapsed: 97, timestamp: Date(), artwork: cover, tint: NSColor(srgbRed: 0.55, green: 0.34, blue: 0.45, alpha: 1))
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist · 45 min", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist · 20 min", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Revisar la maqueta del notch", detail: "Deep Work · Notion", done: false, tint: violet),
        ShellNotchTask(id: "d", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green),
        ShellNotchTask(id: "e", title: "Escribir el changelog", detail: "Budgy · Todoist", done: true, tint: green)]
    feed.canCreate = true
    feed.rhythm = ShellNotchRhythm(tasksDone: 5, tasksTotal: 8, phoneMinutes: 12)
    view.feed = feed
    try checks.expect("Something playing marks the notch as playing", view.state.playing)
    resize()
    try snapshot(view, root.appendingPathComponent("notch-tabs-collapsed-playing.png"))
    try checks.expect("The collapsed session shows the artwork and an equalizer that animates only while playing",
        view.collapsedArtwork != nil && view.equalizerBuilt && !view.equalizer.isHidden && view.equalizer.animating)
    view.state.reduceMotion = true; resize()
    try checks.expect("Reduced motion stops the equalizer", !view.equalizer.animating)
    view.state.reduceMotion = false
    view.state.hover(true); resize()
    try checks.expect("Opening on Bloque shows Pausar, Descanso and Terminar and tells composition", opened.last == .block
        && view.buttons["toggle"]?.isHidden == false && view.buttons["finish"]?.isHidden == false && view.tabButtons.count == 4)
    try snapshot(view, root.appendingPathComponent("notch-tab-block.png"))
    view.tabButtons[.music]!.performClick(nil); resize()
    try checks.expect("Música: a click on its tab shows the player, hides the session buttons and builds only that view",
        view.state.shownTab == .music && opened.last == .music && view.musicView?.isHidden == false
            && view.buttons["toggle"]?.isHidden == true && view.tasksView == nil && view.rhythmView == nil)
    try checks.expect("Música: the 1 Hz progress runs only while its tab shows and something plays", view.musicView?.timerRunning == true)
    try snapshot(view, root.appendingPathComponent("notch-tab-music.png"))
    view.state.enabled = false; resize()
    try checks.expect("Turning the notch off with Música open stops its timer", !view.state.isOpen && view.musicView?.timerRunning == false)
    view.state.enabled = true; resize()
    for button in view.musicView!.subviews.compactMap({ $0 as? NSButton }) { button.performClick(nil) }
    try checks.expect("Música: anterior, play/pausa and siguiente reach composition", Set(media.map { "\($0)" }) == ["previous", "toggle", "next"])
    view.tabButtons[.tasks]!.performClick(nil); resize()
    try checks.expect("Leaving Música stops its timer", view.musicView?.timerRunning == false && view.musicView?.isHidden == true)
    let tasks = view.tasksView!
    try checks.expect("Tareas: open tasks first, «Hechas 2» folded, «Nueva tarea» shown",
        tasks.rows.compactMap { if case .task(let task) = $0.row { return task.id } else { return nil } } == ["a", "b", "c"]
            && tasks.rows.contains { $0.row == .group(done: 2) } && !tasks.field.isHidden)
    try snapshot(view, root.appendingPathComponent("notch-tab-tasks.png"))
    let crowded = NotchTasksView()
    crowded.frame = NSRect(x: 0, y: 0, width: 400, height: 4 * NotchTasksView.rowHeight + NotchTasksView.footerHeight)
    crowded.update(tasks: (1...5).map { ShellNotchTask(id: "t\($0)", title: "T\($0)", detail: "", done: false) }, more: 0, canCreate: true)
    crowded.activeID = "t5"; crowded.layout()
    try checks.expect("Tareas: the task being worked on keeps a visible row when open tasks overflow",
        crowded.rows.contains { $0.row == NotchTasksView.Row.task(ShellNotchTask(id: "t5", title: "T5", detail: "", done: false)) }
            && crowded.rows.contains { if case .overflow = $0.row { true } else { false } })
    let first = tasks.subviews.compactMap { $0 as? NotchCheck }.first { $0.taskID == "a" }!
    first.performClick(nil)
    try checks.expect("Tareas: a click on the circle completes it at once and asks the organizer", completed == ["a"] && tasks.pending == ["a"])
    first.performClick(nil)
    try checks.expect("Tareas: a second click while pending writes nothing more", completed == ["a"])
    feed.tasks[0].done = true; view.feed = feed
    try checks.expect("A task the organizer confirms done flashes «Hecha» and clears its local mark", view.flashing && tasks.pending.isEmpty)
    tasks.doneFolded = false; resize()
    try snapshot(view, root.appendingPathComponent("notch-tab-tasks-done.png"))
    view.tabButtons[.rhythm]!.performClick(nil); resize()
    try checks.expect("Ritmo: two cards with tasks and focus", opened.last == .rhythm && view.rhythmView?.isHidden == false
        && NotchRhythmView.cards(feed.rhythm, focus: "Hoy 2 h 10").map(\.value) == ["5 de 8 hechas", "2 h 10"]
        && NotchRhythmView.cards(feed.rhythm, focus: "").first?.detail == ""
        && NotchRhythmView.cards(ShellNotchRhythm(), focus: "").map(\.value) == ["—", "—"])
    try snapshot(view, root.appendingPathComponent("notch-tab-rhythm.png"))
    let unchanged = view.feed; view.feed = unchanged
    try checks.expect("An equal feed changes nothing", view.feed == unchanged)
    view.state.hover(false); view.state.update(ready); resize()
    try checks.expect("Ending the session folds the notch", !view.state.isOpen && view.state.resting)
    try snapshot(view, root.appendingPathComponent("notch-resting.png"))
    view.state.hover(true); resize()
    try snapshot(view, root.appendingPathComponent("notch-resting-open.png"))
    try checks.expect("The resting notch opens on the last tab that still exists", view.state.shownTab == .rhythm && view.buttons["toggle"]?.isHidden == true)
    try checks.expect("Notch tabs stay hidden and inactive", !window.isVisible && !NSApp.isActive && actions.isEmpty)
}
