import AppKit

public final class ShellNotchView: NSView {
    public var state: ShellNotchState { didSet { stateChanged(from: oldValue) } }
    /// What the tabs show. Equal feeds change nothing; a new one updates only the tab that shows it.
    public var feed = ShellNotchFeed() { didSet { if oldValue != feed { feedChanged(from: oldValue) } } }
    public var events = ShellNotchEvents()
    public var geometryChanged: () -> Void = {}
    /// "No es trabajo" on the nudge. Opening Deep Work goes through the regular `.show` intention.
    public var snoozeNudge: () -> Void = {}
    public var openedFromNudge: () -> Void = {}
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
        buildControls()
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func stateChanged(from old: ShellNotchState) {
        needsLayout = true; needsDisplay = true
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
        if old.rhythm != feed.rhythm { rhythmView?.rhythm = feed.rhythm }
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
        if state.shown && state.nudging && state.notice != nil { openNotice() }
        else if state.shown && state.nudging { openedFromNudge(); action(.show) }
        else if state.presentation.phase == "finished" { action(.show) }
    }
    /// Top of the open notch's content, under the tab bar when there is one.
    var contentTop: CGFloat { state.notchHeight + (state.tabsEnabled ? 50 : 0) }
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
            // Left wing: the question. Right wing: the "No es trabajo" button (see layoutControls).
            drawText(state.notice ?? "¿Qué estás haciendo?", rect: NSRect(x: 14, y: (bounds.height - 16) / 2, width: ShellNotchState.nudgeWing - 18, height: 18), size: 12)
        } else if !state.isOpen && p.phase != "finished" && p.phase != "ready" {
            // Left wing: the artwork of what plays, or the task. Right wing: «10 / 60 min», or the break's countdown.
            let wing = ShellNotchState.sessionWing, y = (bounds.height - 16) / 2
            let right = (p.phase == "paused" && p.rest == nil ? "Ⅱ " : "") + (p.rest ?? (p.progressMinutes.isEmpty ? p.clock : p.progressMinutes))
            let extra = CGFloat(state.unopenedWing)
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
                drawText(p.objective, rect: NSRect(x: 14, y: y, width: wing - 20 + extra, height: 18), size: 12)
            }
            drawText(right, rect: NSRect(x: bounds.width - wing - extra + 6, y: y, width: wing - 20, height: 18), size: 12, secondary: p.rest != nil, right: true, monospaced: true)
            if let unopened = state.unopenedText {
                // Warm, as T3's own unread: a dot and the count, never the threads themselves.
                let x = bounds.width - extra - 8
                Self.unopenedColor.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: bounds.height / 2 - 3, width: 6, height: 6)).fill()
                drawText(unopened, rect: NSRect(x: x + 10, y: y, width: extra - 4, height: 18), size: 12, color: Self.unopenedColor)
            }
        } else if !state.isOpen {
            guard p.phase == "finished" else { return }
            let width = state.clockWidth
            let x = state.notchWidth > 0 ? bounds.width - width : (bounds.width - width) / 2
            drawText("✓", rect: NSRect(x: 0, y: (bounds.height - 16) / 2, width: width, height: 18), size: 10, centered: true)
            drawText(p.worked, rect: NSRect(x: x, y: (bounds.height - 16) / 2, width: width, height: 18), size: 13, centered: true, monospaced: true)
        } else {
            if state.tabsEnabled { drawTabSelection() }
            guard state.shownTab == .block || !state.tabsEnabled else { return }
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
    /// The dark warning text (`--warnText` of the dark theme): the notch is always black.
    static let unopenedColor = NSColor(srgbRed: 0xE5 / 255.0, green: 0xAC / 255.0, blue: 0x62 / 255.0, alpha: 1)
    func drawText(_ text: String, rect: NSRect, size: CGFloat, secondary: Bool = false, centered: Bool = false, right: Bool = false, monospaced: Bool = false,
                  color: NSColor? = nil) {
        NotchText.draw(text, in: rect, size: size, alpha: color == nil && secondary ? 0.6 : 1, alignment: centered ? .center : right ? .right : .left,
                       monospaced: monospaced, color: color ?? .white)
    }
}

/// Text drawing shared by the notch's views: white on black, medium weight, one truncated line.
enum NotchText {
    static func draw(_ text: String, in rect: NSRect, size: CGFloat, weight: NSFont.Weight = .medium, alpha: CGFloat = 1,
                     alignment: NSTextAlignment = .left, monospaced: Bool = false, color: NSColor = .white, strike: Bool = false) {
        let style = NSMutableParagraphStyle(); style.alignment = alignment; style.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [
            .font: monospaced ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color.withAlphaComponent(alpha), .paragraphStyle: style]
        if strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}
