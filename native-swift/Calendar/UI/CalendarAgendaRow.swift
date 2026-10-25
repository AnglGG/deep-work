import AppKit

final class CalendarAgendaRow:NSView {
    var event:CalendarEvent
    weak var owner:CalendarAgendaView?
    let kind=NSPopUpButton(),start:CalendarButton
    override var isFlipped:Bool{true}
    init(event:CalendarEvent,owner:CalendarAgendaView){
        self.event=event;self.owner=owner;start=CalendarButton("Empezar este bloque",action:{})
        super.init(frame:.zero);start.style=owner.style;start.plain=true
        start.handler={[weak self] in self?.begin()};addSubview(start)
        start.setAccessibilityLabel("Empezar este bloque: " + event.title)
        start.isEnabled = !owner.controller.isSessionActive && owner.controller.agenda.status == "ready"
        kind.isEnabled = !owner.controller.isSessionActive
        kind.addItems(withTitles:["Profundo","Superficial","Ocultar en Deep Work"])
        kind.selectItem(at:["deep","shallow","hidden"].firstIndex(of:owner.controller.workKind(event)) ?? 0)
        kind.target=self;kind.action=#selector(classify);kind.setAccessibilityLabel("Clasificar la serie "+event.title);addSubview(kind)
    }
    required init?(coder:NSCoder){fatalError()}
    func updateState() {
        guard let owner else { return }
        start.setAccessibilityLabel("Empezar este bloque: " + event.title)
        kind.setAccessibilityLabel("Clasificar la serie " + event.title)
        start.isEnabled = !owner.controller.isSessionActive && owner.controller.agenda.status == "ready"
        kind.isEnabled = !owner.controller.isSessionActive
        kind.selectItem(at: ["deep","shallow","hidden"].firstIndex(of: owner.controller.workKind(event)) ?? 0)
        needsDisplay = true
    }
    @objc func classify(){
        do{try owner?.controller.setKind(["deep","shallow","hidden"][max(0,kind.indexOfSelectedItem)],event:event);owner?.render()}
        catch{owner?.message=error.localizedDescription;owner?.needsDisplay=true}
    }
    func begin(){
        guard let owner else{return}
        do{try owner.onStart(owner.controller.prepareStart(event))}catch{owner.message=error.localizedDescription;owner.needsDisplay=true}
    }
    override func layout(){
        super.layout();kind.frame=NSRect(x:max(0,bounds.width-238),y:38,width:100,height:24)
        start.frame=NSRect(x:max(0,bounds.width-132),y:36,width:132,height:28)
    }
    override func draw(_ dirtyRect:NSRect){
        guard let style=owner?.style else{return}
        let format=DateFormatter();format.dateFormat="HH:mm"
        let a=CalendarDates.parse(event.start).map(format.string) ?? "",b=CalendarDates.parse(event.end).map(format.string) ?? ""
        style.text(event.title,in:NSRect(x:0,y:6,width:bounds.width,height:26),size:12)
        style.text(a+"–"+b,in:NSRect(x:0,y:42,width:74,height:18),size:11,color:style.muted)
        style.line.setFill();NSRect(x:0,y:bounds.height-1,width:bounds.width,height:1).fill()
    }
}
