import AppKit

public final class ShellNotchView: NSView {
    public var state: ShellNotchState {
        willSet { if newValue.isOpen != state.isOpen, !newValue.reduceMotion, fades, window != nil { beginFade(to: newValue) } }
        didSet { stateChanged(from: oldValue); startFade() }
    }
    /// What it showed, leaving, while it opens or folds (stepped by the panel's spring).
    var fade: NotchFade?
    var leaving: Leaving?
    /// Where its controls are: it draws nothing, and is what grows with the panel.
    let stage = NotchStage()
    /// The list folded while it was leaving: it goes up once out of sight.
    var listToTop = false
    /// Set by the surface that steps it.
    var fades = false
    /// What the tabs show. Equal feeds change nothing; a new one updates only the tab that shows it.
    public var feed = ShellNotchFeed() { didSet { if oldValue != feed { feedChanged(from: oldValue) } } }
    public var events = ShellNotchEvents()
    public var geometryChanged: () -> Void = {}
    /// The host notice's two answers: open it (click on the wings) and fold it (right-wing button).
    public var openNotice: () -> Void = {}
    public var foldNotice: () -> Void = {}
    /// «Terminar bloque» / «Terminar» (and VoiceOver's press on it): when set, the notch calls this instead of sending
    /// `.finish` to its action, so the host never runs `commands.finish()` nor shows or raises its window
    /// (`SystemNotchSurface.finishOverride`). Nil keeps `.finish`.
    public var finishOverride: (() -> Void)?
    let action: (ShellAction) -> Void
    var buttons: [String: NSButton] = [:]
    var handlers: [NotchHandler] = []
    var tracking: NSTrackingArea?
    var flashing = false
    var flashEnd: DispatchWorkItem?
    // Built on first use: a notch that never opens a tab never creates its views.
    var tabButtons: [ShellNotchTab: NotchTabButton] = [:]
    /// «Despierto»'s content; built the first time the tab shows.
    var keepAwakeView: NotchKeepAwakeView?
    var tasksView: NotchTasksView?
    /// Bloque's checklist circles, one per shown task (reused), inside `blockList`.
    var blockChecks: [NotchCheck] = []
    var blockList: NotchBlockList?
    /// One pending operation per task, shared by Bloque and Tareas: set on a press, released only by `settle` (or, with no
    /// answer, by its timeout with «Sin respuesta»); the answer and the origin's refusal live here too.
    let marks = NotchTaskMarks()
    /// Bloque's view of the shared marks: task id → the done state asked for and not yet answered.
    var blockPending: [String: Bool] { marks.pending }
    /// Answered by `settle` before the lists show it: task id → the origin's state, shown until they agree.
    var blockSettled: [String: Bool] { marks.settled }
    /// The origin refused the last change of a task (from either tab): task id → its reason, on the row's own line.
    var blockRefusals: [String: String] { marks.refusals }
    /// The done state VoiceOver last heard for each checklist task (a value change is announced only when it is real).
    var blockExposed: [String: Bool] = [:]
    /// «y N más» unfolded the whole checklist in place; folds again with «Mostrar menos», when the notch closes or when
    /// the list no longer has rows to unfold.
    var blockExpanded = false {
        didSet {
            guard oldValue != blockExpanded else { return }
            // Folding, once it is out of sight (`endFade`): its list would jump while it leaves.
            if !blockExpanded { if leaving == nil, !leavesControls { blockList?.scrollToTop() } else { listToTop = true } }
            needsLayout = true; needsDisplay = true; fitContent()
        }
    }
    /// The keyboard entry's fold (Esc) or a fold while the panel holds the keyboard: the surface gives it back.
    var keyboardFolded: () -> Void = {}
    /// VoiceOver's view of the texts drawn by hand (clock, title, context, «Después», a notice), reused between reads.
    var accessibleTexts: [String: NotchAccessibleText] = [:]
    public override var isFlipped: Bool { true }
    public init(state: ShellNotchState, action: @escaping (ShellAction) -> Void) {
        self.state = state; self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: state.width, height: state.height))
        wantsLayer = true
        stage.wantsLayer = true; stage.frame = bounds; stage.autoresizingMask = [.width, .height]; addSubview(stage)
        // Always black: the theme tokens resolve to their dark values here.
        appearance = NSAppearance(named: .darkAqua)
        buildControls()
        fitContent()
        marks.expired = { [weak self] id, wanted in self?.pressExpired(id, wanted: wanted) }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func stateChanged(from old: ShellNotchState) {
        needsLayout = true; needsDisplay = true
        if old.isOpen && !state.isOpen || old.sessionActive != state.sessionActive { blockExpanded = false }
        if old.shownTab != state.shownTab || old.tabsEnabled != state.tabsEnabled || old.sessionActive != state.sessionActive { fitContent() }
        if old.isOpen != state.isOpen || old.shownTab != state.shownTab {
            if state.isOpen && state.tabsEnabled { events.opened(state.shownTab) }
        }
    }
    func feedChanged(from old: ShellNotchFeed) {
        // A pending press stays whatever the lists say (an optimistic «hecha», an identical list): only its answer releases it.
        if old.tasks != feed.tasks || old.blockTasks != feed.blockTasks {
            marks.feedsChanged([(old.tasks, feed.tasks), (old.blockTasks, feed.blockTasks)])
            tasksView?.marksChanged()
        }
        if old.tasks != feed.tasks || old.moreTasks != feed.moreTasks || old.canCreate != feed.canCreate {
            tasksView?.update(tasks: feed.tasks, more: feed.moreTasks, canCreate: feed.canCreate)
        }
        if old.nothing != feed.nothing { tasksView?.nothing = feed.nothing }
        if old.undo != feed.undo { tasksView?.undoNotice = feed.undo }
        if old.keepAwake != feed.keepAwake {
            if let content = feed.keepAwake { keepAwakeView?.content = content }
            if state.keepAwakeTab != (feed.keepAwake != nil) { state.keepAwakeTab = feed.keepAwake != nil }
            needsLayout = true
        }
        if feed.blockTasks.count <= ShellNotchFeed.blockTaskLimit { blockExpanded = false }
        if old.blockTask != feed.blockTask || old.blockTasks != feed.blockTasks || old.nextBlock != feed.nextBlock || old.undo != feed.undo
            || old.moreBlockTasks != feed.moreBlockTasks || old.activeTaskID != feed.activeTaskID || old.join != feed.join { needsLayout = true; needsDisplay = true }
        fitContent()
        // A task that turns done (here or in the organizer) flashes «Hecha» on the collapsed notch.
        let wasOpen = Set(old.tasks.filter { !$0.done }.map(\.id))
        if feed.tasks.contains(where: { $0.done && wasOpen.contains($0.id) }) { flashDone() }
    }
    /// Composition's answer to one press of a task's circle (`ShellNotchEvents.complete`, from Bloque or Tareas), on success
    /// and on refusal alike. A press leaves one pending operation per task, shared by both tabs: the row shows the state
    /// asked for with the saving cue (its circle dimmed under a thin turning arc, static with Reduce Motion, and «guardando…»)
    /// and ignores further presses until this answer, whatever the feed does meanwhile (an optimistic «hecha», a list back
    /// identical); with no answer in `marks.timeout` (30 s) the press is released with «Sin respuesta». `done` is the task's
    /// state in its origin after the answer (the state asked for on success, the one it kept on refusal), shown until the feed
    /// agrees. A `refusal` is shown on its own line under the task's row in both tabs (muted warning colour, the whole
    /// width), read in its checkbox's name and announced once to VoiceOver; it stays until the task changes, is pressed again
    /// or leaves. `queued`: the change is accepted locally and reaches the origin later (offline): the press is released, the
    /// row shows `done` with a muted «pendiente de sincronizar» in the refusal's slot, read in its name and announced once,
    /// until the task changes away from that state, is pressed again, leaves, or a later answer arrives without `queued`.
    /// Composition confirms a queued write once it reaches the origin with `settle(…, done: <that state>, refusal: nil,
    /// queued: false)`: the note goes, unannounced; if the task was pressed again meanwhile (for the other state), that
    /// press keeps waiting for an answer of its own (`NotchTaskMarks`, «Confirmations»).
    /// After a timeout, a late answer updates the row only if no new press of that task happened since; while a newer press
    /// waits it is taken as the old press's answer and ignored (`NotchTaskMarks`, «Late answers»). Keyboard focus stays on the
    /// task's row. Unknown ids are ignored. Main thread.
    public func settle(taskID: String, done: Bool, refusal: String? = nil, queued: Bool = false) {
        let feeds = (feed.tasks.filter { $0.id == taskID } + feed.blockTasks.filter { $0.id == taskID }).map(\.done)
        let wasQueued = marks.queued[taskID]
        let outcome = marks.settle(taskID, done: done, refusal: refusal, queued: queued, feeds: feeds)
        if outcome == .confirmed { marksChanged(); return }
        guard case .answered(let wanted) = outcome else { return }
        marksChanged()
        if let refusal, !feeds.isEmpty { announceRefusal(taskID, asked: wanted ?? !done, reason: refusal) }
        else if let state = marks.queued[taskID], wasQueued != state { announceQueued(taskID, done: state) }
    }
    /// Both tabs redraw a change of the shared marks and the panel refits (a refusal's line comes or goes).
    func marksChanged() {
        tasksView?.marksChanged()
        needsLayout = true; needsDisplay = true; fitContent()
    }
    /// A press whose answer never came: released, its row back to the feed's state with «Sin respuesta».
    func pressExpired(_ id: String, wanted: Bool) {
        marksChanged()
        announceRefusal(id, asked: wanted, reason: NotchTaskMarks.noAnswer)
    }
    /// Once per queued answer: «Revisar el copy hecha, pendiente de sincronizar».
    func announceQueued(_ id: String, done: Bool) {
        guard let title = (feed.tasks + feed.blockTasks).first(where: { $0.id == id })?.title else { return }
        NotchAnnouncer.announce("«\(title)» \(done ? "hecha" : "reabierta"), \(NotchQueuedLine.text)", from: self)
    }
    func announceRefusal(_ id: String, asked: Bool, reason: String) {
        guard let title = (feed.tasks + feed.blockTasks).first(where: { $0.id == id })?.title else { return }
        NotchAnnouncer.announce("No se pudo \(asked ? "completar" : "reabrir") «\(title)»: \(reason)", from: self)
    }
    public override func layout() { super.layout(); if !leavesControls { layoutControls(); layoutTabs(); NotchKeyboard.chain(keyViews) } }
    // VoiceOver: the collapsed notch is one button («task, 32:10 restantes») that opens it; open, its drawn texts and
    // its buttons in reading order (NotchAccessibility.swift).
    public override func isAccessibilityElement() -> Bool { collapsedAccessibilityLabel != nil }
    public override func accessibilityRole() -> NSAccessibility.Role? { collapsedAccessibilityLabel != nil ? .button : .group }
    public override func accessibilityLabel() -> String? { collapsedAccessibilityLabel }
    public override func accessibilityChildren() -> [Any]? { NSAccessibility.unignoredChildren(from: accessibleChildren) }
    public override func accessibilityPerformPress() -> Bool { collapsedAccessibilityLabel != nil && accessibilityOpen() }
    public override func accessibilityPerformCancel() -> Bool { accessibilityFold() }
    /// The panel's keys, read by VoiceOver as its help (`ShellNotchView.keyboardHelp`).
    public override func accessibilityHelp() -> String? { state.isOpen || collapsedAccessibilityLabel != nil ? Self.keyboardHelp : nil }
    /// Esc folds the open notch while it has keyboard focus and gives the keyboard back (`SystemNotchSurface.focusControls`).
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && accessibilityFold() { keyboardFolded(); return }
        super.keyDown(with: event)
    }
    public override func cancelOperation(_ sender: Any?) { if accessibilityFold() { keyboardFolded() } }
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    public override func mouseEntered(with event: NSEvent) { state.hover(true); geometryChanged() }
    public override func mouseExited(with event: NSEvent) { state.hover(false); geometryChanged() }
    /// While what is seen still grows, a press would fall on another task than the one under the pointer; while it leaves, on none.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit != nil && (fade?.small == true || leavesControls) ? self : hit
    }
    public override func mouseDown(with event: NSEvent) {
        if state.shown && state.noticeInWings { openNotice() }
        else if state.presentation.phase == "finished" { action(.show) }
    }
    /// Top of the open notch's content, under the tab bar when there is one.
    var contentTop: CGFloat { state.notchHeight + (state.tabsEnabled ? CGFloat(ShellNotchState.tabBarHeight) : 0) }
    /// Bloque's content, lowered a little under the tabs so it sits centered in the taller panel.
    var blockTop: CGFloat { contentTop + (state.tabsEnabled ? 26 : 0) }
    /// The notch's shape: square above, where the screen ends, and round below.
    var outline: NSBezierPath {
        let radius: CGFloat = state.isOpen ? 28 : 12, path = NSBezierPath()
        path.move(to: .zero); path.line(to: NSPoint(x: bounds.width, y: 0))
        path.line(to: NSPoint(x: bounds.width, y: bounds.height - radius))
        path.curve(to: NSPoint(x: bounds.width - radius, y: bounds.height), controlPoint1: NSPoint(x: bounds.width, y: bounds.height), controlPoint2: NSPoint(x: bounds.width, y: bounds.height))
        path.line(to: NSPoint(x: radius, y: bounds.height))
        path.curve(to: NSPoint(x: 0, y: bounds.height - radius), controlPoint1: NSPoint(x: 0, y: bounds.height), controlPoint2: NSPoint(x: 0, y: bounds.height))
        path.close(); return path
    }
    public override func draw(_ dirtyRect: NSRect) {
        let path = outline
        NSColor.black.setFill(); path.fill()
        drawContent()
    }
    /// All but its black ground.
    func drawContent() {
        guard state.shown || state.isOpen else { return }
        if let reach = fade?.reach, reach < 1, let context = NSGraphicsContext.current?.cgContext {
            // What it draws itself, as its controls: smaller around the middle of the top.
            context.translateBy(x: bounds.width / 2 * (1 - reach), y: 0); context.scaleBy(x: reach, y: reach)
        }
        let p = state.presentation
        if state.noticeInWings {
            // Left wing: the notice. Right wing: its fold button (see layoutControls).
            drawText(state.notice ?? "", rect: noticeTextRect, size: 12)
        } else if !state.isOpen && p.phase != "finished" && p.phase != "ready" {
            // Left wing: the task. Right wing: the clock and its ring.
            // Always in its place beside the camera, also while the panel is still folding: neither with its height nor with its sides.
            let wing = ShellNotchState.sessionWing, strip = CGFloat(state.notchHeight), y = (strip - 16) / 2
            let left = max(0, (bounds.width - state.collapsedWidth) / 2), right = bounds.width - left
            if flashing {
                let check = NSRect(x: left + 14, y: (strip - 14) / 2, width: 14, height: 14)
                NSColor(srgbRed: 0.31, green: 0.82, blue: 0.55, alpha: 1).setFill(); NSBezierPath(ovalIn: check).fill()
                drawText("Hecha", rect: NSRect(x: left + 34, y: y, width: wing - 40, height: 18), size: 12, secondary: true)
            } else {
                // The task being worked on when there is one (the same title as Bloque's).
                NotchText.draw(blockTitleText, in: NSRect(x: left + 14, y: y, width: wing - 22, height: 18), size: 12, weight: .semibold,
                               alpha: p.phase == "paused" ? 0.75 : 1, color: Theme.white)
            }
            // The clock left over and, in the same 12 pt box, the ring of time worked (a pause mark when paused).
            let mark = NSRect(x: right - 14 - 12, y: (strip - 12) / 2, width: 12, height: 12)
            if p.phase == "paused" {
                Theme.warnText.setFill()
                NSBezierPath(roundedRect: NSRect(x: mark.minX + 2, y: mark.minY + 1, width: 2.8, height: 10), xRadius: 0.8, yRadius: 0.8).fill()
                NSBezierPath(roundedRect: NSRect(x: mark.minX + 7, y: mark.minY + 1, width: 2.8, height: 10), xRadius: 0.8, yRadius: 0.8).fill()
            } else {
                Self.drawRing(in: mark, fraction: CGFloat(p.fraction ?? 0), color: feed.sky.last ?? Theme.white)
            }
            NotchText.draw(p.clock, in: NSRect(x: right - wing + 6, y: (strip - 17) / 2, width: mark.minX - 8 - (right - wing + 6), height: 17),
                           size: 13, weight: .semibold, alpha: p.phase == "paused" ? 0.8 : 1, alignment: .right, monospaced: true, color: Theme.white)
        } else if !state.isOpen {
            guard p.phase == "finished" else { return }
            let width = state.clockWidth
            let x = state.notchWidth > 0 ? bounds.width - width : (bounds.width - width) / 2, y = (CGFloat(state.notchHeight) - 16) / 2
            drawText("✓", rect: NSRect(x: 0, y: y, width: width, height: 18), size: 10, centered: true)
            drawText(p.worked, rect: NSRect(x: x, y: y, width: width, height: 18), size: 13, centered: true, monospaced: true)
        } else {
            if state.tabsEnabled {
                if state.shownTab == .block && state.sessionActive { drawBlock() } else if state.sessionActive { drawSessionSummary() }
                return
            }
            let top = blockTop
            drawText(p.clock, rect: NSRect(x: 22, y: top + 28, width: 78, height: 23), size: 17, centered: true, monospaced: true)
            drawText(p.phase == "paused" ? "en pausa" : p.mode == "stopwatch" ? "llevas" : "quedan",
                rect: NSRect(x: 22, y: top + 52, width: 78, height: 15), size: 8.5, secondary: true, centered: true)
            drawText(p.objective, rect: NSRect(x: 118, y: top + 4, width: bounds.width - 140, height: 19), size: 13)
            drawText(p.progress.isEmpty ? "Llevas " + p.worked : p.progress,
                rect: NSRect(x: 118, y: top + 28, width: bounds.width - 140, height: 17), size: 11, secondary: true, monospaced: true)
        }
    }
    func flashDone() {
        flashing = true; needsLayout = true; needsDisplay = true
        flashEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in self?.flashing = false; self?.needsLayout = true; self?.needsDisplay = true }
        flashEnd = end; DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: end)
    }
    func drawText(_ text: String, rect: NSRect, size: CGFloat, secondary: Bool = false, centered: Bool = false, right: Bool = false, monospaced: Bool = false) {
        NotchText.draw(text, in: rect, size: size, alpha: secondary ? 0.6 : 1, alignment: centered ? .center : right ? .right : .left,
                       monospaced: monospaced)
    }
}

/// Text drawing shared by the notch's views: white on black, medium weight, one truncated line.
enum NotchText {
    /// Sees every string the notch draws (checks count what a render shows); nil outside them.
    static var drawn: ((String) -> Void)?
    static func draw(_ text: String, in rect: NSRect, size: CGFloat, weight: NSFont.Weight = .medium, alpha: CGFloat = 1,
                     alignment: NSTextAlignment = .left, monospaced: Bool = false, color: NSColor = .white, strike: Bool = false) {
        let style = NSMutableParagraphStyle(); style.alignment = alignment; style.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [
            .font: monospaced ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color.withAlphaComponent(alpha), .paragraphStyle: style]
        if strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        (text as NSString).draw(in: rect, withAttributes: attributes)
        drawn?(text)
    }
    static func width(_ text: String, size: CGFloat, weight: NSFont.Weight = .medium) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }
    /// `text` as drawn in `width`: whole when it fits, else cut at a character and ended with «…» (an origin's refusal can
    /// run to 60 characters; its full text stays in the row's accessible name).
    static func fitted(_ text: String, width: CGFloat, size: CGFloat, weight: NSFont.Weight = .medium) -> String {
        guard Self.width(text, size: size, weight: weight) > width else { return text }
        let characters = Array(text)
        var low = 0, high = characters.count
        while low < high {
            let mid = (low + high + 1) / 2
            let candidate = String(characters.prefix(mid)).trimmingCharacters(in: .whitespaces) + "…"
            if Self.width(candidate, size: size, weight: weight) <= width { low = mid } else { high = mid - 1 }
        }
        return String(characters.prefix(low)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
