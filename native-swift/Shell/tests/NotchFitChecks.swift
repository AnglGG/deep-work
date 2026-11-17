import AppKit
@testable import AppShell

/// The compact tabbed notch: tabs right under the physical notch, every tab's panel ends 16 pt under its content with
/// no empty band and the tabs' heights stay close, Bloque's layout with a muted «Pausar» and «Descartar», the «Bloque
/// descartado · Deshacer» wings after it, the hover bin of Tareas with its in-place «Tarea eliminada · Deshacer», and
/// the collapsed resting shapes. Storyboard frames (dark only: the notch
/// is always black) go to the run directory as notch-fit-*.png.
func notchFitChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.progressMinutes = "27 / 60 min"; running.fraction = 27.8 / 60
    var paused = ShellPresentation(phase: "paused", clock: "32:10", objective: running.objective, worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    paused.progress = running.progress; paused.progressMinutes = running.progressMinutes; paused.fraction = running.fraction
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "Hoy 2 h 10")

    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block; state.hover(true)
    var discarded = 0, deleted: [String] = [], actions: [ShellAction] = [], undos = 0
    var events = ShellNotchEvents()
    events.discard = { discarded += 1 }; events.delete = { deleted.append($0) }; events.undoDelete = { undos += 1 }
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    var feed = ShellNotchFeed()
    feed.blockTask = "Conectar pagos con Stripe"
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1)
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist · 45 min", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist · 20 min", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    feed.canCreate = true
    feed.rhythm = ShellNotchRhythm(tasksDone: 5, tasksTotal: 8, phoneMinutes: 12)
    feed.nowPlaying = ShellNowPlaying(title: "Lofi para programar", artist: "Chillhop Music", app: "Spotify", playing: false, duration: 231, elapsed: 97)
    view.feed = feed
    resize()

    /// Bands of the panel (under the tab bar) with no drawn pixel: the largest inside, and the one at the bottom.
    func emptyBands() throws -> (inner: Int, bottom: Int, side: Int) {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        func lit(_ x: Int, _ y: Int) -> Bool {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return max(color.redComponent, color.greenComponent, color.blueComponent) > 0.04
        }
        let top = Int(view.contentTop * scale), bottom = rep.pixelsHigh, inset = Int(30 * scale)
        // One flag per pixel row under the tab bar: anything drawn across the panel (corners left out).
        let rows = (top..<bottom).map { y in stride(from: inset, to: rep.pixelsWide - inset, by: 2).contains { lit($0, y) } }
        let tail = rows.reversed().prefix { !$0 }.count
        var inner = 0, run = 0
        for value in rows.dropLast(tail) { run = value ? 0 : run + 1; inner = max(inner, run) }
        var left = 0
        while left < rep.pixelsWide / 2, !(top..<bottom - tail).contains(where: { lit(left, $0) }) { left += 1 }
        return (Int(CGFloat(inner) / scale), Int(CGFloat(tail) / scale), Int(CGFloat(left) / scale))
    }

    /// Every string a render of `target` shows: what the notch draws and the visible buttons' and fields' text.
    func shownText(_ target: NSView) -> [String] {
        var drawn: [String] = []
        NotchText.drawn = { drawn.append($0) }
        defer { NotchText.drawn = nil }
        let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds)!
        target.cacheDisplay(in: target.bounds, to: rep)
        func walk(_ view: NSView) -> [String] {
            guard !view.isHidden else { return [] }
            var own: [String] = []
            if let button = view as? NotchButton { own = [button.caption] }
            else if let button = view as? NSButton { own = [button.title] }
            else if let field = view as? NSTextField { own = [field.stringValue] }
            return own + view.subviews.flatMap(walk)
        }
        return drawn + target.subviews.flatMap(walk)
    }
    func occurrences(_ text: String, in target: NSView) -> Int {
        shownText(target).reduce(0) { $0 + $1.lowercased().components(separatedBy: text.lowercased()).count - 1 }
    }
    try checks.expect("Bloque: compact width (400 pt of content, 16 pt margins) unless the session's wings are wider",
        view.contentWidth == CGFloat(view.state.width) - 32 && view.state.width == max(185 + 224 + 60, ShellNotchState.tabsWidth))
    try checks.expect("Bloque: the panel ends 16 pt under the controls row (\(view.state.height) = \(view.contentTop) + \(view.blockHeight) + 16, discard \(String(describing: view.buttons["discard"]?.isHidden)))",
        CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && view.buttons["discard"].map { !$0.isHidden } == true)
    var bands = try emptyBands()
    try checks.expect("Bloque running: no empty band over 24 pt and ≤16 pt at the bottom (\(bands))", bands.inner <= 24 && bands.bottom <= 18 && bands.side <= 18)
    try checks.expect("Bloque running: «En curso» once, top right", occurrences("En curso", in: view) == 1 && occurrences("en pausa", in: view) == 0)
    try snapshot(view, root.appendingPathComponent("notch-fit-block-running.png"))
    try checks.expect("Tabs sit 2 pt under the physical notch (no black band over them) and the content 8 pt under the tabs",
        view.tabFrame(0).minY == 32 + 2 && view.tabFrame(0).height == 28 && view.contentTop == view.tabFrame(0).maxY + 8)
    /// The brightest pixel inside a button, sampled from the panel's render (the caption's glyphs left out by a margin).
    func fill(_ button: NSView) -> CGFloat {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        let x = Int((button.frame.maxX - 6) * scale), y = Int(button.frame.midY * scale)
        guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 1 }
        return max(color.redComponent, color.greenComponent, color.blueComponent)
    }
    let pause = view.buttons["toggle"] as! NotchButton
    try checks.expect("«Pausar» is a muted pill (fill \(fill(pause)) like the others, not white)", fill(pause) < 0.35 && fill(pause) > 0.08)
    try checks.expect("Bloque's discard reads «Descartar», as its notice says", (view.buttons["discard"] as? NotchButton)?.caption == "Descartar"
        && view.buttons["discard"]?.toolTip?.contains("evento del calendario se queda") == true)
    let row = ["toggle", "rest", "finish"].compactMap { view.buttons[$0] }
    try checks.expect("Bloque: Pausar, Descanso and Terminar are one compact row; «Descartar» sits apart on the right",
        row.count == 3 && Set(row.map(\.frame.minY)).count == 1 && row.allSatisfy { $0.frame.height == 30 }
            && view.buttons["discard"]!.frame.minY == row[0].frame.minY
            && view.buttons["discard"]!.frame.minX - row[2].frame.maxX >= 24 && view.buttons["discard"]!.frame.maxX <= view.contentLeft + view.contentWidth)
    // «Descartar» is a quiet destructive text button: no fill around its ✕ and word (the notch's black shows through),
    // the word in the error colour, lighter than the answers and after them in reading order.
    let discard = view.buttons["discard"] as! NotchButton, finish = view.buttons["finish"] as! NotchButton
    let (edges, inked): ([CGFloat], Int) = {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!; view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        func bright(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB).map { max($0.redComponent, $0.greenComponent, $0.blueComponent) } ?? 1
        }
        let frame = discard.frame
        let edges = [bright(frame.minX + 3, frame.midY), bright(frame.maxX - 3, frame.midY), bright(frame.midX, frame.minY + 3), bright(frame.midX, frame.maxY - 3)]
        var red = 0
        for x in stride(from: Int(frame.minX * scale), to: Int(frame.maxX * scale), by: 1) {
            for y in stride(from: Int(frame.minY * scale), to: Int(frame.maxY * scale), by: 1) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.redComponent > 0.7, c.greenComponent < 0.5 { red += 1 }
            }
        }
        return (edges, red)
    }()
    var errorInk = NSColor.clear
    view.effectiveAppearance.performAsCurrentDrawingAppearance { errorInk = Theme.error.usingColorSpace(.sRGB)! }
    func luminance(_ c: NSColor) -> CGFloat {
        func ch(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * ch(c.redComponent) + 0.7152 * ch(c.greenComponent) + 0.0722 * ch(c.blueComponent)
    }
    let inkContrast = (luminance(errorInk) + 0.05) / 0.05
    try checks.expect("«Descartar» has no fill: its padding is the notch's black (\(edges.map { String(format: "%.2f", $0) })) while Terminar is a pill (\(fill(finish)))",
        edges.allSatisfy { $0 < 0.04 } && fill(finish) > 0.08 && discard.destructive)
    try checks.expect("…its ✕ and word are the error colour (\(inked) red px), ≥ 4.5:1 on the black (\(String(format: "%.1f", inkContrast)):1)",
        inked > 20 && inkContrast >= 4.5)
    try checks.expect("…and it reads last: right of Pausar · Descanso · Terminar and narrower than Terminar",
        discard.frame.minX > finish.frame.maxX && discard.frame.width < finish.frame.width + 12)
    view.buttons["discard"]!.performClick(nil)
    try checks.expect("«Descartar» asks composition once and is no session command", discarded == 1 && actions.isEmpty)

    view.state.update(paused); resize()
    bands = try emptyBands()
    try checks.expect("Bloque paused: «Seguir», same fit (\(bands))", (view.buttons["toggle"] as? NotchButton)?.caption == "Seguir" && bands.inner <= 24 && bands.bottom <= 18)
    let pausedText = shownText(view)
    try checks.expect("Bloque paused: «En pausa» is rendered once, beside the timer, and no «En curso» (\(pausedText.filter { $0.lowercased().contains("pausa") || $0.contains("curso") }))",
        occurrences("en pausa", in: view) == 1 && occurrences("en curso", in: view) == 0 && pausedText.contains("en pausa"))
    try snapshot(view, root.appendingPathComponent("notch-fit-block-paused.png"))
    var noTask = feed; noTask.blockTask = nil; view.feed = noTask; resize()
    try checks.expect("Bloque without a task line shrinks by its row", CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && !view.blockTaskShown)
    view.feed = feed

    // After «Descartar»: no session; the wings say so and offer «Deshacer» (ShellHost.showNotchNotice).
    var after = view.state
    after.update(ready); after.notice = "Bloque descartado"; after.noticeFold = "Deshacer"
    let notice = ShellNotchView(state: after) { _ in }
    var undone = 0
    notice.foldNotice = { undone += 1 }
    notice.frame.size = NSSize(width: notice.state.width, height: notice.state.height); notice.layoutSubtreeIfNeeded(); notice.layout()
    try snapshot(notice, root.appendingPathComponent("notch-fit-discarded-undo.png"))
    // Its «Deshacer» is Tareas' undo pill (the same factory, type and style), not the plain grey answer of other notices.
    let tasksUndo = NotchTasksView().undoButton
    guard let wingUndo = notice.buttons["noticeUndo"] as? NotchButton else { try checks.expect("The discard notice has an undo pill", false); return }
    /// The pill's own paint (rendered alone, so the backdrop under it does not count): its fill near the right end.
    func pillFill(_ button: NotchButton) -> [CGFloat] {
        let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds)!; button.cacheDisplay(in: button.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / button.bounds.height
        let color = rep.colorAt(x: Int((button.bounds.maxX - 5) * scale), y: Int(button.bounds.midY * scale))?.usingColorSpace(.sRGB)
        return color.map { [$0.redComponent, $0.greenComponent, $0.blueComponent, $0.alphaComponent] } ?? []
    }
    let tasksHost = ShellNotchView(state: view.state) { _ in }
    tasksHost.state.tab = .tasks; tasksHost.feed = { var f = feed; f.tasksUndo = ShellNotchUndoNotice(text: "Tarea eliminada", detail: "Tests del webhook"); return f }()
    tasksHost.frame.size = NSSize(width: tasksHost.state.width, height: tasksHost.state.height); tasksHost.layoutSubtreeIfNeeded(); tasksHost.layout()
    let tasksPill = tasksHost.tasksView!.undoButton
    let (wingFill, tasksFill) = (pillFill(wingUndo), pillFill(tasksPill))
    try checks.expect("«Bloque descartado»'s «Deshacer» is the Tareas undo pill: NotchButton, pill, prominent, ↶, same caption and fill (\(wingFill.map { String(format: "%.2f", $0) }) vs \(tasksFill.map { String(format: "%.2f", $0) }))",
        type(of: wingUndo) == type(of: tasksUndo) && wingUndo.pill && tasksUndo.pill && wingUndo.prominent && tasksUndo.prominent
            && !wingUndo.destructive && wingUndo.accent == nil && wingUndo.caption == tasksUndo.caption && wingUndo.caption == "Deshacer"
            && wingUndo.image?.accessibilityDescription == tasksUndo.image?.accessibilityDescription && wingUndo.pillWidth == tasksUndo.pillWidth
            && wingFill.count == 4 && zip(wingFill, tasksFill).allSatisfy { abs($0 - $1) < 0.02 } && wingFill[3] > 0.1)
    try checks.expect("…it sits in the right wing, inside the notch's height, and the grey «Más tarde»-style answer is hidden",
        !wingUndo.isHidden && notice.buttons["snooze"]!.isHidden && wingUndo.frame.minX >= notice.bounds.width - ShellNotchState.nudgeWing
            && wingUndo.frame.maxX <= notice.bounds.width - 12 && wingUndo.frame.minY >= 2 && wingUndo.frame.maxY <= notice.state.notchHeight - 2
            && occurrences("Deshacer", in: notice) == 1 && occurrences("Bloque descartado", in: notice) == 1)
    wingUndo.performClick(nil)
    try checks.expect("After «Descartar» the wings say «Bloque descartado» and offer «Deshacer», which answers once", notice.state.nudging && undone == 1)
    var other = notice.state; other.noticeFold = "Más tarde"; notice.state = other; notice.layoutSubtreeIfNeeded(); notice.layout()
    try checks.expect("Other notices keep their quiet text answer", wingUndo.isHidden && !notice.buttons["snooze"]!.isHidden)

    view.state.update(running); view.state.tab = .music; resize()
    bands = try emptyBands()
    try checks.expect("Música fits: header, progress and controls with no empty band (\(bands))",
        CGFloat(view.state.height) == view.contentTop + NotchMusicView.height(feed.nowPlaying) + 16 && bands.inner <= 24 && bands.bottom <= 18)
    try snapshot(view, root.appendingPathComponent("notch-fit-music.png"))
    let block = view.blockHeight, music = NotchMusicView.height(feed.nowPlaying)
    try checks.expect("Música stays compact: within 16 pt of Bloque (\(music) vs \(block)), artwork 72", abs(music - block) <= 16 && NotchMusicView.artSide == 72)
    let play = view.musicView!.subviews.first { $0 is NotchPlayButton }!
    let playFill: CGFloat = {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!; view.cacheDisplay(in: view.bounds, to: rep)
        let frame = play.convert(play.bounds, to: view), scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        let color = rep.colorAt(x: Int((frame.minX + 6) * scale), y: Int(frame.midY * scale))?.usingColorSpace(.sRGB)
        return color.map { max($0.redComponent, $0.greenComponent, $0.blueComponent) } ?? 1
    }()
    try checks.expect("Música's play button is muted too (fill \(playFill))", playFill < 0.4)
    var silent = feed; silent.nowPlaying = nil; view.feed = silent; resize()
    try checks.expect("Música with nothing playing is two lines tall", CGFloat(view.state.height) == view.contentTop + 42 + 16 && (try emptyBands()).bottom <= 18)
    view.feed = feed

    view.state.tab = .tasks; resize()
    let tasks = view.tasksView!
    bands = try emptyBands()
    try checks.expect("Tareas fits its rows, «Hechas» and the field (\(bands))",
        CGFloat(view.state.height) == view.contentTop + 2 * NotchTasksView.rowHeight + NotchTasksView.groupHeight + NotchTasksView.fieldHeight + 8 + 16
            && bands.inner <= 24 && bands.bottom <= 18)
    let moved = NSEvent.mouseEvent(with: .mouseMoved, location: tasks.convert(NSPoint(x: 100, y: NotchTasksView.rowHeight + 10), to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
    tasks.mouseMoved(with: moved); tasks.layoutSubtreeIfNeeded()
    try checks.expect("Tareas: hovering a row shows its bin, on that row only", tasks.hoveredID == "b" && !tasks.trash.isHidden
        && tasks.trash.taskID == "b" && tasks.trash.frame.minY >= NotchTasksView.rowHeight && tasks.trash.frame.maxY <= 2 * NotchTasksView.rowHeight)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-hover-delete.png"))
    let tall = view.state.height
    tasks.trash.performClick(nil); resize()
    try checks.expect("The bin deletes once, hides the row at once and the notch shrinks by it", deleted == ["b"]
        && !tasks.rows.contains { $0.row == .task(feed.tasks[1]) } && view.state.height == tall - Double(NotchTasksView.rowHeight) && tasks.trash.isHidden)
    var refused = feed; refused.tasks[1].error = "Todoist no lo dejó borrar: sin permiso"
    view.feed = refused; resize()
    try checks.expect("A refusal brings the row back with the origin's error inline under its title, no modal", tasks.rows.contains { if case .task(let task) = $0.row { task.id == "b" && task.error != nil } else { false } }
        && view.state.height == tall && window.attachedSheet == nil)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-refused.png"))
    var gone = feed; gone.tasks.remove(at: 1); view.feed = gone; resize()
    try checks.expect("Once the origin confirms, the row is gone", !tasks.tasks.contains { $0.id == "b" })
    // Right after a delete the list carries «Tarea eliminada · title» with «Deshacer», in place of the gone row.
    let withoutNotice = view.state.height
    var undoable = gone; undoable.tasksUndo = ShellNotchUndoNotice(text: "Tarea eliminada", detail: "Tests del webhook")
    view.feed = undoable; resize()
    bands = try emptyBands()
    try checks.expect("The undo notice sits over the list, its «Deshacer» on the right, and the panel grows by it (\(bands))",
        !tasks.undoButton.isHidden && tasks.undoButton.frame.maxX <= tasks.bounds.width && tasks.undoButton.frame.maxY <= NotchTasksView.noticeHeight
            && view.state.height == withoutNotice + Double(NotchTasksView.noticeHeight) && tasks.rows.first?.y == NotchTasksView.noticeHeight
            && bands.bottom <= 18)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-undo-notice.png"))
    tasks.undoButton.performClick(nil)
    try checks.expect("Its «Deshacer» answers composition once", undos == 1)
    view.feed = gone; resize()
    try checks.expect("Without the notice the list is back to its height", view.state.height == withoutNotice && tasks.undoButton.isHidden)
    var noDelete = view.events; noDelete.delete = nil; view.events = noDelete
    tasks.mouseMoved(with: moved); tasks.layoutSubtreeIfNeeded()
    try checks.expect("Without a delete answer there is no bin", tasks.trash.isHidden)

    view.state.tab = .rhythm; resize()
    bands = try emptyBands()
    try checks.expect("Ritmo: two cards and nothing under them (\(bands))",
        CGFloat(view.state.height) == view.contentTop + NotchRhythmView.cardHeight + 16 && bands.bottom <= 18)
    try snapshot(view, root.appendingPathComponent("notch-fit-rhythm.png"))
    let heights = [view.blockHeight, NotchMusicView.height(feed.nowPlaying), view.contentHeight(for: .tasks), NotchRhythmView.cardHeight]
    try checks.expect("Tab heights stay close (\(heights)): ≤ 48 pt apart", heights.max()! - heights.min()! <= 48)

    // Collapsed: the session's wings, and the resting panel over the notch with no session (just the notch's black).
    view.state.hover(false); view.state.update(running); resize()
    try checks.expect("Collapsed session: notch height only", view.state.height == 32 && !view.state.isOpen)
    try snapshot(view, root.appendingPathComponent("notch-fit-collapsed-session.png"))
    view.state.update(ready); resize()
    try checks.expect("Resting with no session: exactly the physical notch (\(view.state.width)×\(view.state.height))",
        view.state.resting && view.state.width == 185 && view.state.height == 32 && view.tabButtons.values.allSatisfy(\.isHidden))
    try snapshot(view, root.appendingPathComponent("notch-fit-collapsed-resting.png"))
    try checks.expect("Notch fit stays hidden", !window.isVisible && !NSApp.isActive)
}
