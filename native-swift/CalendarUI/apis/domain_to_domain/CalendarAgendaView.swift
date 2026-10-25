import AppKit

public final class CalendarAgendaView:NSView {
    let controller:CalendarController,style:CalendarStyle,onStart:(PreparedCalendarStart)throws->Void
    let scroll=NSScrollView(),content=NSView()
    var rows:[CalendarAgendaRow]=[],refreshButton:CalendarButton!,disclosure:CalendarButton!,message="",expanded=true
    public var onDisclosureChange: (() -> Void)?
    var headers:[NSTextField]=[]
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
        let summary = controller.agendaEvents.first.map { "Agenda · " + $0.title } ?? "Agenda · hoy y mañana"
        disclosure.title = (expanded ? "▾ ":"▸ ") + summary
        disclosure.setAccessibilityLabel("Agenda de hoy y mañana (⌘J)")
        disclosure.setAccessibilityValue(expanded)
        disclosure.toolTip = summary
        scroll.isHidden = !expanded;refreshButton.isHidden = !expanded
        headers.forEach{$0.removeFromSuperview()};headers=[]
        let previous = rows
        rows = controller.agendaEvents.map { event in
            let row = previous.first { $0.event == event } ?? CalendarAgendaRow(event: event, owner: self)
            row.updateState()
            if row.superview == nil { content.addSubview(row) }
            return row
        }
        previous.filter { old in !rows.contains { $0 === old } }.forEach { $0.removeFromSuperview() }
        for day in Array(Set(controller.agendaEvents.map(controller.agendaDay))).sorted().reversed() {
            let label=NSTextField(labelWithString:day);label.textColor=style.foreground;label.font = .systemFont(ofSize:12)
            label.setAccessibilityRole(.staticText);headers.append(label);content.addSubview(label)
        }
        needsLayout=true;needsDisplay=true
    }
    public override func layout(){
        super.layout();disclosure.frame=NSRect(x:0,y:0,width:bounds.width,height:28)
        refreshButton.frame=NSRect(x:bounds.width-106,y:44,width:90,height:28)
        scroll.frame=NSRect(x:16,y:80,width:bounds.width-32,height:max(0,bounds.height-106))
        let height=max(scroll.contentSize.height, CGFloat(rows.count)*82+CGFloat(headers.count)*32)
        content.frame=NSRect(x:0,y:0,width:scroll.contentSize.width,height:height)
        var y=height,last=""
        for row in rows {
            let day=controller.agendaDay(row.event)
            if day != last {y-=32;headers.first{$0.stringValue==day}?.frame=NSRect(x:0,y:y,width:content.bounds.width,height:22);last=day}
            y-=82;row.frame=NSRect(x:0,y:y,width:content.bounds.width,height:78)
        }
        scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,height-scroll.contentSize.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    public override func draw(_ dirtyRect:NSRect){
        if expanded {
            style.background.withAlphaComponent(0.8).setFill();NSBezierPath(roundedRect:NSRect(x:0,y:36,width:bounds.width,height:bounds.height-36),xRadius:8,yRadius:8).fill()
            style.text("Hoy y mañana",in:NSRect(x:16,y:48,width:bounds.width-122,height:20),weight:.medium)
        }
        style.text(message.isEmpty ? (controller.isSessionActive ? "Termina la sesión actual para empezar otro bloque." : controller.queryText(controller.agenda)):message,in:NSRect(x:0,y:bounds.height-22,width:bounds.width,height:20),size:11,color:style.muted)
    }
}
