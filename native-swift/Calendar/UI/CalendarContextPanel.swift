import AppKit

final class CalendarContextPanel: CalendarPopover {
    weak var screen: CalendarScreen?
    var event: CalendarEvent?, segment: CalendarSegmentEntry?
    let heading = NSTextField(wrappingLabelWithString: "")
    let interval = NSTextField(wrappingLabelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let close = CalendarButton("Cerrar", action: {})
    let viewport = NSScrollView(), body = CalendarEditorBody()
    var start: CalendarButton!, edit: CalendarButton!
    init() { super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    func configure(screen: CalendarScreen, start: CalendarButton, edit: CalendarButton) {
        self.screen = screen; self.start = start; self.edit = edit
        viewport.drawsBackground = false; viewport.hasVerticalScroller = true; viewport.autohidesScrollers = true
        viewport.documentView = body; addSubview(viewport)
        for label in [heading, interval, detail] {
            label.maximumNumberOfLines = 3; label.lineBreakMode = .byTruncatingTail
            body.addSubview(label)
        }
        heading.font = .systemFont(ofSize: 14, weight: .medium)
        interval.font = .systemFont(ofSize: 11); detail.font = .systemFont(ofSize: 11)
        for control in [start, edit, close] { control.style = screen.style; body.addSubview(control) }
        start.emphasized = true; start.wrapsTitle = true; edit.plain = true; close.plain = true
        close.handler = { [weak screen] in screen?.dismissContext() }
        setAccessibilityLabel("Acciones de la actividad seleccionada")
    }
    @discardableResult func reload(event: CalendarEvent, segment: CalendarSegmentEntry?) -> Bool {
        guard let screen else { return false }
        let changed = self.event != event || self.segment != segment
        self.event = event; self.segment = segment
        heading.stringValue = event.title; heading.toolTip = event.title
        let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.dateFormat = "HH:mm"
        interval.stringValue = (CalendarDates.parse(event.start).map(format.string) ?? "") + "–" + (CalendarDates.parse(event.end).map(format.string) ?? "")
        if let segment {
            detail.stringValue = CalendarFormat.duration(segment.elapsedMs) + " efectivos" + (segment.open ? " · En curso" : "")
        } else {
            let elapsed = screen.plansByKey[event.planKey]?.elapsedMs ?? 0
            detail.stringValue = elapsed > 0 ? CalendarFormat.duration(elapsed) + " registrados para este bloque" : ""
        }
        detail.toolTip = detail.stringValue
        heading.textColor = screen.style.foreground
        interval.textColor = screen.style.muted; detail.textColor = screen.style.muted
        close.style = screen.style
        start.title = "Empezar «\(event.title)»"; start.setAccessibilityLabel(start.title); start.toolTip = start.title
        start.isHidden = segment != nil
        start.isEnabled = !screen.controller.isSessionActive && !["personal", "hidden"].contains(screen.controller.workKind(event))
        edit.title = segment == nil ? "Editar bloque" : "Editar trabajo"; edit.setAccessibilityLabel(edit.title)
        edit.isHidden = false; edit.isEnabled = true; close.isEnabled = true
        // Bind to the displayed occurrence, never to another selection at invocation time.
        start.handler = { [weak self, weak screen] in
            guard let self, presented, self.event == event, self.segment == nil else { return }
            screen?.requestStart(event)
        }
        edit.handler = { [weak self, weak screen] in
            guard let self, presented, self.event == event, self.segment == segment else { return }
            screen?.openEditor(event, segment: segment)
        }
        close.nextKeyView = start.isHidden || !start.isEnabled ? edit : start
        start.nextKeyView = edit; edit.nextKeyView = close
        needsLayout = true; needsDisplay = true
        return changed
    }
    func contentHeight(width: CGFloat, arrange: Bool = false) -> CGFloat {
        let inner = max(1, width - 32)
        func labelHeight(_ label: NSTextField, width: CGFloat) -> CGFloat {
            min(51, max(16, ceil(label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)).height)))
        }
        let titleHeight = labelHeight(heading, width: inner - 64)
        var y = 16 + max(28, titleHeight) + 6
        if arrange { heading.frame = NSRect(x: 16, y: 16, width: inner-64, height: titleHeight); close.frame = NSRect(x: width-72, y: 12, width: 56, height: 28) }
        if arrange { interval.frame = NSRect(x: 16, y: y, width: inner, height: 16) }; y += 24
        detail.isHidden = detail.stringValue.isEmpty
        if !detail.isHidden {
            let height = labelHeight(detail, width: inner)
            if arrange { detail.frame = NSRect(x: 16, y: y, width: inner, height: height) }; y += height+8
        }
        if !start.isHidden {
            let height = start.wrappedHeight(width: inner)
            if arrange { start.frame = NSRect(x: 16, y: y, width: inner, height: height) }; y += height+8
        }
        if arrange { edit.frame = NSRect(x: 16, y: y, width: inner, height: 28) }; y += 40
        return y
    }
    override func layout() {
        super.layout(); viewport.frame = bounds
        body.frame = NSRect(x: 0, y: 0, width: viewport.contentSize.width, height: contentHeight(width: viewport.contentSize.width, arrange: true))
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let style = screen?.style else { return }
        style.background.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        style.popoverLine.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()
    }
    override func cancelOperation(_ sender: Any?) { screen?.dismissContext() }
}
