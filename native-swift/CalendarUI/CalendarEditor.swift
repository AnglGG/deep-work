import AppKit

final class CalendarEditor: NSView {
    weak var screen: CalendarScreen?
    let event: CalendarEvent?
    let title = NSTextField(), start = NSDatePicker(), end = NSDatePicker(), expectation = NSTextField()
    let priority = NSButton(checkboxWithTitle:"Prioridad del día", target:nil, action:nil)
    let kind = NSPopUpButton()
    var controls: [CalendarButton] = []
    var message = "", deleting = false
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen, event: CalendarEvent?, draft: CalendarEvent?) {
        self.screen = screen; self.event = event; super.init(frame:.zero)
        let value = draft ?? event
        title.stringValue = value?.title ?? ""
        title.placeholderString = "Título del bloque"; title.setAccessibilityLabel("Título del bloque")
        expectation.placeholderString = "Qué quieres terminar"; expectation.setAccessibilityLabel("Qué quieres terminar")
        for (picker,label,date) in [(start,"Inicio",value.flatMap { CalendarDates.parse($0.start) } ?? Date()),(end,"Final",value.flatMap { CalendarDates.parse($0.end) } ?? Date().addingTimeInterval(1800))] {
            picker.datePickerStyle = .textFieldAndStepper; picker.datePickerElements = [.yearMonthDay,.hourMinute]
            picker.dateValue = date; picker.setAccessibilityLabel(label); addSubview(picker)
        }
        for view in [title,expectation,priority,kind] as [NSView] { addSubview(view) }
        kind.addItems(withTitles:["Profundo","Superficial","Ocultar en Deep Work"])
        kind.setAccessibilityLabel("Clasificar la serie")
        if let event {
            let plan = screen.controller.plans().first { $0.key == event.planKey }
            expectation.stringValue = plan?.expectation ?? ""; priority.state = plan?.priority == true ? .on:.off
            kind.selectItem(at: ["deep","shallow","hidden"].firstIndex(of:screen.controller.workKind(event)) ?? 0)
        }
        add("Guardar") { [weak self] in self?.save() }
        add("Cancelar") { [weak screen] in screen?.closeEditor() }
        add("Eliminar") { [weak self] in self?.remove() }
        add("Empezar este bloque") { [weak self] in self?.startBlock() }
        let readonly = event.map { !$0.ownedWithoutGuests } ?? false
        title.isEnabled = !readonly; start.isEnabled = !readonly; end.isEnabled = !readonly
        controls[0].title = readonly ? "Guardar plan":"Guardar"
        kind.isEnabled = !screen.controller.isSessionActive
        controls[2].isHidden = event == nil || readonly || event?.recurrent == true
        controls[3].isHidden = event == nil || screen.selectedSegment != nil
        expectation.isHidden = event == nil || screen.selectedSegment != nil; priority.isHidden = expectation.isHidden
        kind.isHidden = expectation.isHidden
        if readonly { message = "Solo lectura: evento ajeno o con invitados." }
    }
    required init?(coder:NSCoder) { fatalError() }
    func add(_ title: String, action:@escaping ()->Void) {
        let button = CalendarButton(title,action:action); button.style = screen!.style; controls.append(button); addSubview(button)
    }
    override func layout() {
        super.layout(); let w = bounds.width
        title.frame = NSRect(x:18,y:52,width:w-36,height:28)
        start.frame = NSRect(x:18,y:94,width:w-36,height:28); end.frame = NSRect(x:18,y:146,width:w-36,height:28)
        priority.frame = NSRect(x:18,y:180,width:w-36,height:24); expectation.frame = NSRect(x:18,y:208,width:w-36,height:26)
        kind.frame = NSRect(x:18,y:240,width:w-36,height:26)
        for (index,button) in controls.enumerated() { button.frame = NSRect(x:18+CGFloat(index%2)*(w-36)/2,y:bounds.height-76+CGFloat(index/2)*34,width:(w-44)/2,height:28) }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let style=screen?.style else{return}; style.background.setFill(); NSBezierPath(roundedRect:bounds,xRadius:12,yRadius:12).fill()
        style.line.setStroke(); NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12).stroke()
        style.text(event == nil ? "Nuevo bloque":"Editar bloque",in:NSRect(x:18,y:15,width:bounds.width-36,height:25),size:17,weight:.medium)
        for (label,y) in [("Título",34.0),("Inicio",76),("Final",128)] { style.text(label,in:NSRect(x:18,y:y,width:100,height:18),size:11,color:style.muted) }
        style.text(message,in:NSRect(x:18,y:max(268,bounds.height-118),width:bounds.width-36,height:30),size:11,color:style.muted)
    }
}
