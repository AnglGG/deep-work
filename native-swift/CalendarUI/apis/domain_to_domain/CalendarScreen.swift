import AppKit

public final class CalendarScreen: NSView {
    let controller: CalendarController
    let style: CalendarStyle
    let onStart: (PreparedCalendarStart) throws -> Void
    let scroll = NSScrollView(), timeline = CalendarTimeline()
    let sticky = CalendarStickyHeader()
    var buttons: [String: CalendarButton] = [:]
    var editor: CalendarEditor?, chooser: CalendarChooser?
    var selected: CalendarEvent?, selectedSegment: CalendarSegmentEntry?
    var feedback = "", deleteArmed = false, lastRange = ""
    public override var isFlipped: Bool { true }
    public init(controller: CalendarController, size: NSSize = NSSize(width: 560, height: 660), dark: Bool = false,
                onStart: @escaping (PreparedCalendarStart) throws -> Void = { _ in }) {
        self.controller = controller; style = CalendarStyle(dark: dark); self.onStart = onStart
        super.init(frame: NSRect(origin: .zero, size: size))
        timeline.screen = self; scroll.documentView = timeline; scroll.hasVerticalScroller = true
        scroll.drawsBackground = false; addSubview(scroll); sticky.screen = self; addSubview(sticky); buildControls(); render()
        setAccessibilityLabel("Calendario · Previsto y Realizado")
    }
    required init?(coder: NSCoder) { fatalError() }
    public func refresh() { controller.refresh(); render() }
    public func render() {
        let wide = bounds.width >= 740
        if !wide && controller.week { controller.setRange(controller.range.start, week: false) }
        buttons["week"]?.isHidden = !wide; buttons["day"]?.isHidden = !wide
        buttons["undo"]?.isEnabled = controller.canUndo
        buttons["new"]?.isEnabled = controller.settings.enabled && controller.schedule.status == "ready"
        timeline.reload(); layoutControls(); needsDisplay = true
        let range = CalendarDates.text(controller.range.start)
        if range != lastRange {
            lastRange = range
            let now = Date(), same = Calendar.current.isDate(now, inSameDayAs: controller.range.start)
            let hour = Double(Calendar.current.component(.hour, from: now)) + Double(Calendar.current.component(.minute, from: now))/60
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, (same ? hour-1 : 8)*64)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
    public func pulse() { timeline.needsDisplay = true }
    func perform(_ work: () throws -> Void) {
        do { try work(); feedback = "" } catch { feedback = error.localizedDescription }
        render()
    }
    public override func layout() { super.layout(); layoutControls() }
    public override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
            perform { try controller.undo() }; return
        }
        if event.keyCode == 53 { closeEditor(); chooser?.removeFromSuperview(); chooser = nil; return }
        super.keyDown(with: event)
    }
    func closeEditor() { editor?.removeFromSuperview(); editor = nil; timeline.selection = nil; render() }
}
