import AppKit

public final class CalendarAgendaView:NSView {
    let controller:CalendarController,style:CalendarStyle,onStart:(PreparedCalendarStart)throws->Void
    let scroll=NSScrollView(),content=CalendarAgendaContent()
    var rows:[CalendarAgendaRow]=[],refreshButton:CalendarButton!,disclosure:CalendarButton!,message="",expanded=true
    public var onDisclosureChange: (() -> Void)?
    var headers:[NSTextField]=[]
    var scrollAnchor: (String, CGFloat)?
    public override var isFlipped:Bool{true}
    public init(controller:CalendarController,dark:Bool=false,onStart:@escaping(PreparedCalendarStart)throws->Void){
        self.controller=controller;style=CalendarStyle(dark:dark);self.onStart=onStart
        super.init(frame:NSRect(x:0,y:0,width:340,height:240))
        scroll.documentView=content;scroll.hasVerticalScroller=true;scroll.drawsBackground=false;addSubview(scroll)
        refreshButton=CalendarButton("Actualizar"){[weak self] in self?.controller.refreshAgenda();self?.render()}
        disclosure=CalendarButton("▾ Agenda · hoy y mañana"){[weak self] in
            guard let self else{return};setExpanded(!expanded)
        }
        disclosure.style=style;disclosure.plain=true;disclosure.alignLeading=true;addSubview(disclosure)
        refreshButton.style=style;refreshButton.plain=true;addSubview(refreshButton);render()
    }
    required init?(coder:NSCoder){fatalError()}
    public var isExpanded: Bool { expanded }
    public func setExpanded(_ value: Bool) {
        expanded = value
        if value { controller.refreshAgenda() }
        render(); onDisclosureChange?()
    }
    public func focusSummary() { window?.makeFirstResponder(disclosure) }
    public override func cancelOperation(_ sender: Any?) { setExpanded(false); focusSummary() }
    public func render(){
        let summary = "Agenda · hoy y mañana"
        disclosure.title = (expanded ? "▾ ":"▸ ") + summary
        disclosure.setAccessibilityLabel("Agenda de hoy y mañana (⌘J)")
        disclosure.setAccessibilityValue(expanded)
        disclosure.toolTip = summary
        scroll.isHidden = !expanded;refreshButton.isHidden = !expanded
        needsLayout = true; needsDisplay = true
        guard expanded else { return }
        let events = controller.agendaEvents
        rememberScrollAnchor()
        let previousHeaders = headers
        var days: Set<String> = []
        headers = events.filter { days.insert(dayKey($0)).inserted }.map { event in
            let key = dayKey(event)
            let label = previousHeaders.first { $0.identifier?.rawValue == key } ?? NSTextField(labelWithString: "")
            label.identifier = NSUserInterfaceItemIdentifier(key); label.stringValue = controller.agendaDay(event)
            label.textColor = style.foreground; label.font = .systemFont(ofSize: 12)
            label.setAccessibilityRole(.staticText)
            if label.superview == nil { content.addSubview(label) }
            return label
        }
        previousHeaders.filter { old in !headers.contains { $0 === old } }.forEach { $0.removeFromSuperview() }
        let previous = rows
        rows = events.map { event in
            let row = previous.first { $0.event.occurrenceKey == event.occurrenceKey } ?? CalendarAgendaRow(event: event, owner: self)
            row.event = event; row.updateState()
            if row.superview == nil { content.addSubview(row) }
            return row
        }
        previous.filter { old in !rows.contains { $0 === old } }.forEach { $0.removeFromSuperview() }
        needsLayout=true;needsDisplay=true
    }

    public override func draw(_ dirtyRect:NSRect){
        if expanded {
            style.background.withAlphaComponent(0.8).setFill();NSBezierPath(roundedRect:NSRect(x:0,y:36,width:bounds.width,height:bounds.height-36),xRadius:8,yRadius:8).fill()
            style.text("Hoy y mañana",in:NSRect(x:16,y:48,width:bounds.width-122,height:20),weight:.medium)
        }
        style.text(message.isEmpty ? (controller.isSessionActive ? "Termina la sesión actual para empezar otro bloque." : controller.queryText(controller.agenda)):message,in:NSRect(x:0,y:bounds.height-22,width:bounds.width,height:20),size:11,color:style.muted)
    }
}
