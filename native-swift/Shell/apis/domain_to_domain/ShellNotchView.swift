import AppKit

public final class ShellNotchView: NSView {
    public var state: ShellNotchState { didSet { stateChanged(from: oldValue) } }
    /// What the tabs show. Equal feeds change nothing; a new one updates only the tab that shows it.
    public var feed = ShellNotchFeed() { didSet { if oldValue != feed { feedChanged(from: oldValue) } } }
    public var events = ShellNotchEvents()
    public var geometryChanged: () -> Void = {}
    /// The host notice's two answers: open it (click on the wings) and fold it (right-wing button).
    public var openNotice: () -> Void = {}
    public var foldNotice: () -> Void = {}
    let action: (ShellAction) -> Void
    var buttons: [String: NSButton] = [:]
    var handlers: [NotchHandler] = []
    var tracking: NSTrackingArea?
    var flashing = false
    var flashEnd: DispatchWorkItem?
    // Built on first use: a notch that never opens a tab never creates its views.
    var tabButtons: [ShellNotchTab: NSButton] = [:]
    var musicView: NotchMusicView?
    var tasksView: NotchTasksView?
    var rhythmView: NotchRhythmView?
    lazy var equalizer: NotchEqualizer = { let view = NotchEqualizer(); addSubview(view); return view }()
    public override var isFlipped: Bool { true }
    public init(state: ShellNotchState, action: @escaping (ShellAction) -> Void) {
        self.state = state; self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: state.width, height: state.height))
        wantsLayer = true
        // Always black: the theme tokens resolve to their dark values here.
        appearance = NSAppearance(named: .darkAqua)
        buildControls()
        fitContent()
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func stateChanged(from old: ShellNotchState) {
        needsLayout = true; needsDisplay = true
        if old.shownTab != state.shownTab || old.tabsEnabled != state.tabsEnabled || old.sessionActive != state.sessionActive { fitContent() }
        if old.isOpen != state.isOpen || old.shownTab != state.shownTab {
            if state.isOpen && state.tabsEnabled { events.opened(state.shownTab) }
        }
    }
    func feedChanged(from old: ShellNotchFeed) {
        state.playing = feed.nowPlaying?.playing ?? false
        if old.nowPlaying != feed.nowPlaying { musicView?.nowPlaying = feed.nowPlaying }
        if old.tasks != feed.tasks || old.moreTasks != feed.moreTasks || old.canCreate != feed.canCreate {
            tasksView?.update(tasks: feed.tasks, more: feed.moreTasks, canCreate: feed.canCreate)
        }
        if old.tasksUndo != feed.tasksUndo { tasksView?.undoNotice = feed.tasksUndo }
        if old.rhythm != feed.rhythm { rhythmView?.rhythm = feed.rhythm }
        if old.blockTask != feed.blockTask { needsDisplay = true }
        fitContent()
        // A task that turns done (here or in the organizer) flashes «Hecha» on the collapsed notch.
        let wasOpen = Set(old.tasks.filter { !$0.done }.map(\.id))
        if feed.tasks.contains(where: { $0.done && wasOpen.contains($0.id) }) { flashDone() }
        // Only the collapsed artwork and the music tab's tint are drawn here.
        if old.nowPlaying?.artwork !== feed.nowPlaying?.artwork || old.nowPlaying?.playing != feed.nowPlaying?.playing { needsDisplay = true }
    }
    public override func layout() { super.layout(); layoutControls(); layoutTabs() }
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    public override func mouseEntered(with event: NSEvent) { state.hover(true); geometryChanged() }
    public override func mouseExited(with event: NSEvent) { state.hover(false); geometryChanged() }
    public override func mouseDown(with event: NSEvent) {
        if state.shown && state.nudging { openNotice() }
        else if state.presentation.phase == "finished" { action(.show) }
    }
    /// Top of the open notch's content, under the tab bar when there is one.
    var contentTop: CGFloat { state.notchHeight + (state.tabsEnabled ? CGFloat(ShellNotchState.tabBarHeight) : 0) }
    /// Bloque's content, lowered a little under the tabs so it sits centered in the taller panel.
    var blockTop: CGFloat { contentTop + (state.tabsEnabled ? 26 : 0) }
    public override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = state.isOpen ? 28 : 12
        let path = NSBezierPath()
        path.move(to: .zero); path.line(to: NSPoint(x: bounds.width, y: 0))
        path.line(to: NSPoint(x: bounds.width, y: bounds.height - radius))
        path.curve(to: NSPoint(x: bounds.width - radius, y: bounds.height), controlPoint1: NSPoint(x: bounds.width, y: bounds.height), controlPoint2: NSPoint(x: bounds.width, y: bounds.height))
        path.line(to: NSPoint(x: radius, y: bounds.height))
        path.curve(to: NSPoint(x: 0, y: bounds.height - radius), controlPoint1: NSPoint(x: 0, y: bounds.height), controlPoint2: NSPoint(x: 0, y: bounds.height))
        path.close()
        NSColor.black.setFill(); path.fill()
        // The music tab takes its color from the artwork, fading into black (as ILoveNotch's player).
        if state.isOpen && state.tabsEnabled && state.shownTab == .music, let tint = feed.nowPlaying?.tint {
            NSGraphicsContext.saveGraphicsState(); path.addClip()
            NSGradient(colors: [tint.withAlphaComponent(0.55), tint.withAlphaComponent(0.18), .clear])?
                .draw(in: bounds, angle: -70)
            NSGraphicsContext.restoreGraphicsState()
        }
        guard state.shown || state.isOpen else { return }
        let p = state.presentation
        if state.nudging {
            // Left wing: the notice. Right wing: its fold button (see layoutControls).
            drawText(state.notice ?? "", rect: NSRect(x: 14, y: (bounds.height - 16) / 2, width: ShellNotchState.nudgeWing - 18, height: 18), size: 12)
        } else if !state.isOpen && p.phase != "finished" && p.phase != "ready" {
            // Left wing: the artwork of what plays, or the task. Right wing: the clock and its ring, or the break's countdown.
            let wing = ShellNotchState.sessionWing, y = (bounds.height - 16) / 2
            if flashing {
                let check = NSRect(x: 14, y: (bounds.height - 14) / 2, width: 14, height: 14)
                NSColor(srgbRed: 0.31, green: 0.82, blue: 0.55, alpha: 1).setFill(); NSBezierPath(ovalIn: check).fill()
                drawText("Hecha", rect: NSRect(x: 34, y: y, width: wing - 40, height: 18), size: 12, secondary: true)
            } else if let artwork = collapsedArtwork {
                let side = min(20, bounds.height - 8), frame = NSRect(x: 14, y: (bounds.height - side) / 2, width: side, height: side)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5).addClip()
                artwork.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
                NSGraphicsContext.restoreGraphicsState()
            } else {
                // The task being worked on when there is one (the same title as Bloque's).
                NotchText.draw(blockTitleText, in: NSRect(x: 14, y: y, width: wing - 22, height: 18), size: 12, weight: .semibold,
                               alpha: p.phase == "paused" ? 0.75 : 1, color: Theme.white)
            }
            if let rest = p.rest {
                drawText(rest, rect: NSRect(x: bounds.width - wing + 6, y: y, width: wing - 20, height: 18), size: 12, secondary: true, right: true, monospaced: true)
            } else {
                // The clock left over and, in the same 12 pt box, the ring of time worked (a pause mark when paused).
                let mark = NSRect(x: bounds.width - 14 - 12, y: (bounds.height - 12) / 2, width: 12, height: 12)
                if p.phase == "paused" {
                    Theme.warnText.setFill()
                    NSBezierPath(roundedRect: NSRect(x: mark.minX + 2, y: mark.minY + 1, width: 2.8, height: 10), xRadius: 0.8, yRadius: 0.8).fill()
                    NSBezierPath(roundedRect: NSRect(x: mark.minX + 7, y: mark.minY + 1, width: 2.8, height: 10), xRadius: 0.8, yRadius: 0.8).fill()
                } else {
                    Self.drawRing(in: mark, fraction: CGFloat(p.fraction ?? 0))
                }
                NotchText.draw(p.clock, in: NSRect(x: bounds.width - wing + 6, y: (bounds.height - 17) / 2, width: mark.minX - 8 - (bounds.width - wing + 6), height: 17),
                               size: 13, weight: .semibold, alpha: p.phase == "paused" ? 0.8 : 1, alignment: .right, monospaced: true, color: Theme.white)
            }
        } else if !state.isOpen {
            guard p.phase == "finished" else { return }
            let width = state.clockWidth
            let x = state.notchWidth > 0 ? bounds.width - width : (bounds.width - width) / 2
            drawText("✓", rect: NSRect(x: 0, y: (bounds.height - 16) / 2, width: width, height: 18), size: 10, centered: true)
            drawText(p.worked, rect: NSRect(x: x, y: (bounds.height - 16) / 2, width: width, height: 18), size: 13, centered: true, monospaced: true)
        } else {
            if state.tabsEnabled { drawTabSelection() }
            if state.tabsEnabled {
                if state.shownTab == .block && state.sessionActive { drawBlock() } else if state.sessionActive { drawSessionSummary() }
                return
            }
            let top = blockTop
            drawText(p.clock, rect: NSRect(x: 22, y: top + 28, width: 78, height: 23), size: 17, centered: true, monospaced: true)
            drawText(p.phase == "paused" ? "en pausa" : p.mode == "stopwatch" ? "llevas" : "quedan",
                rect: NSRect(x: 22, y: top + 52, width: 78, height: 15), size: 8.5, secondary: true, centered: true)
            drawText(p.objective, rect: NSRect(x: 118, y: top + 4, width: bounds.width - 140, height: 19), size: 13)
            drawText(p.rest.map { "Descanso · " + $0 } ?? (p.progress.isEmpty ? "Llevas " + p.worked : p.progress),
                rect: NSRect(x: 118, y: top + 28, width: bounds.width - 140, height: 17), size: 11, secondary: true, monospaced: p.rest == nil)
        }
    }
    /// The artwork the collapsed session shows: only while something plays and no «Hecha» flashes.
    var collapsedArtwork: NSImage? { flashing ? nil : feed.nowPlaying.flatMap { $0.playing ? $0.artwork : nil } }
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
}
