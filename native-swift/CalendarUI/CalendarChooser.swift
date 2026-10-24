import AppKit

final class CalendarChooser: NSView {
    weak var screen: CalendarScreen?
    let enabled = NSButton(checkboxWithTitle:"Guardar en Calendario",target:nil,action:nil)
    let destination = NSPopUpButton()
    let scroll=NSScrollView(),list=NSView()
    var visible: [NSButton] = []
    var buttons: [CalendarButton] = []
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen) {
        self.screen=screen; super.init(frame:.zero)
        enabled.state=screen.controller.settings.enabled ? .on:.off; addSubview(enabled)
        destination.addItems(withTitles:screen.controller.calendars.filter(\.writable).map(\.title))
        let ids=screen.controller.calendars.filter(\.writable).map(\.id)
        destination.selectItem(at:ids.firstIndex(of:screen.controller.settings.destination) ?? -1)
        destination.setAccessibilityLabel("Destino de escritura"); addSubview(destination)
        scroll.documentView=list;scroll.hasVerticalScroller=true;scroll.drawsBackground=false;addSubview(scroll)
        for option in screen.controller.calendars {
            let button=NSButton(checkboxWithTitle:option.title+(option.writable ? "":" · solo lectura"),target:nil,action:nil)
            button.state=screen.controller.settings.visibleIDs.contains(option.id) ? .on:.off
            visible.append(button); list.addSubview(button)
        }
        let save=CalendarButton("Guardar") { [weak self] in self?.save() }
        let allow=CalendarButton("Solicitar acceso") { [weak screen] in screen?.controller.connect(ask:true) { result in if case .failure(let error)=result { screen?.feedback=error.localizedDescription }; screen?.refresh() } }
        let close=CalendarButton("Cerrar") { [weak self] in self?.removeFromSuperview() }
        buttons=[save,allow,close]; for button in buttons { button.style=screen.style; addSubview(button) }
    }
    required init?(coder:NSCoder){fatalError()}
    func save() {
        guard let screen else{return}
        let options=screen.controller.calendars
        let ids=options.enumerated().compactMap { visible[$0.offset].state == .on ? $0.element.id:nil }
        let writable=options.filter(\.writable)
        let target=writable.indices.contains(destination.indexOfSelectedItem) ? writable[destination.indexOfSelectedItem].id:screen.controller.settings.destination
        screen.perform { try screen.controller.configure(enabled:enabled.state == .on,destination:target,visibleIDs:ids) }
        screen.refresh(); removeFromSuperview()
    }
    override func layout() {
        super.layout(); enabled.frame=NSRect(x:12,y:12,width:252,height:24)
        destination.frame=NSRect(x:12,y:58,width:252,height:28)
        scroll.frame=NSRect(x:12,y:104,width:252,height:max(30,bounds.height-150))
        list.frame=NSRect(x:0,y:0,width:scroll.contentSize.width,height:CGFloat(visible.count*28))
        for (i,button) in visible.enumerated(){button.frame=NSRect(x:0,y:CGFloat((visible.count-i-1)*28),width:list.bounds.width,height:24)}
        for (i,button) in buttons.enumerated(){button.frame=NSRect(x:12+CGFloat(i)*84,y:bounds.height-38,width:80,height:28)}
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let style=screen?.style else{return}; style.background.setFill(); NSBezierPath(roundedRect:bounds,xRadius:8,yRadius:8).fill()
        style.line.setStroke(); NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:8,yRadius:8).stroke()
        style.text("Destino de escritura",in:NSRect(x:14,y:40,width:240,height:18),size:11,color:style.muted)
        style.text("Calendarios visibles",in:NSRect(x:14,y:84,width:240,height:18),size:11,color:style.muted)
    }
}
