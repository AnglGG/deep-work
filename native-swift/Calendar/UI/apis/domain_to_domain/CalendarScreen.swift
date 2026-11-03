import AppKit

public final class CalendarScreen: NSView {
    let controller: CalendarController
    let style: CalendarStyle
    let presentationNow: () -> Date
    let finishedPlanKeys: () -> Set<String>
    let onStart: (PreparedCalendarStart) throws -> Void
    let scroll = NSScrollView(), timeline = CalendarTimeline()
    let sticky = CalendarStickyHeader()
    let contextPanel = CalendarContextPanel()
    var scrollObservation: NSObjectProtocol?
    let menuButton = NSPopUpButton()
    public var onStarted: () -> Void = {}
    public var onRefresh: () throws -> Void = {}
    var displayedPlans: [CalendarPlan] = []
    var plansByKey: [String: CalendarPlan] = [:]
    var buttons: [String: CalendarButton] = [:]
    var editor: CalendarEditor?, chooser: CalendarChooser?
    var startChoice: CalendarStartChoice?
    var daySummary: CalendarDaySummary?
    let summaryScroll = NSScrollView()
    var selected: CalendarEvent?, selectedSegment: CalendarSegmentEntry?
    var feedback = "", deleteArmed = false, lastRange = ""
    var initialScrollPending = true
    public var reservesCompletionBand = false {
        didSet {
            guard reservesCompletionBand != oldValue else { return }
            needsLayout = true; needsDisplay = true
        }
    }
    public override var isFlipped: Bool { true }
    public init(controller: CalendarController, size: NSSize = NSSize(width: 560, height: 660), dark: Bool = false, presentationNow: @escaping () -> Date = Date.init, finishedPlanKeys: @escaping () -> Set<String> = { [] },
                onStart: @escaping (PreparedCalendarStart) throws -> Void = { _ in }) {
        self.finishedPlanKeys = finishedPlanKeys
        self.controller = controller; style = CalendarStyle(dark: dark); self.onStart = onStart; self.presentationNow = presentationNow
        super.init(frame: NSRect(origin: .zero, size: size))
        timeline.screen = self; scroll.documentView = timeline; scroll.hasVerticalScroller = true
        scroll.drawsBackground = false; addSubview(scroll); sticky.screen = self; addSubview(sticky); buildControls(); buildMenu()
        contextPanel.configure(screen: self, start: buttons["start-plan"]!, edit: buttons["edit-plan"]!); addSubview(contextPanel)
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollObservation = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in self?.layoutContextPanel() }
        render()
        setAccessibilityLabel("Calendario · Previsto y Realizado")
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { if let scrollObservation { NotificationCenter.default.removeObserver(scrollObservation) } }
    public func refresh() { controller.refresh(); render() }
    public func render() {
        let wide = bounds.width >= 740
        if !wide && controller.week { controller.setRange(controller.range.start, week: false) }
        buttons["week"]?.isHidden = !wide; buttons["day"]?.isHidden = !wide
        buttons["undo"]?.isEnabled = controller.canUndo
        buttons["new"]?.isEnabled = controller.settings.enabled && controller.schedule.status == "ready"
        let plans = controller.plans(); displayedPlans = plans; plansByKey = Dictionary(plans.map { ($0.key,$0) }, uniquingKeysWith: { a,_ in a })
        sticky.allDay.reload(screen: self); layoutControls(plans: plans); needsDisplay = true
        let range = CalendarDates.text(controller.range.start)
        if range != lastRange {
            lastRange = range
            initialScrollPending = true
        }
        if initialScrollPending && window != nil && !isHiddenOrHasHiddenAncestor { scrollToRange() }
    }
    public var isEditing: Bool { editor != nil || startChoice != nil }
    public func pulse() { timeline.needsDisplay = true }
    func perform(_ work: () throws -> Void) {
        do { try work(); feedback = "" } catch { feedback = error.localizedDescription }
        render()
    }
    public override func layout() {
        super.layout()
        guard !isHiddenOrHasHiddenAncestor else { return }
        if bounds.width < 740 && controller.week { render(); return }
        buttons["week"]?.isHidden = bounds.width < 740; buttons["day"]?.isHidden = bounds.width < 740
        layoutControls()
        if initialScrollPending && window != nil && !isHiddenOrHasHiddenAncestor { scrollToRange() }
    }
    func scrollToRange() {
        let now = presentationNow(), same = Calendar.current.isDate(now, inSameDayAs: controller.range.start)
        let hour = Double(Calendar.current.component(.hour, from: now)) + Double(Calendar.current.component(.minute, from: now))/60
        let requested = max(0, (same ? hour-1 : 8)*Double(CalendarGeometry.hour))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(requested, max(0, timeline.frame.height - scroll.contentSize.height))))
        scroll.reflectScrolledClipView(scroll.contentView); initialScrollPending = false
    }
}
