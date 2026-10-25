import AppKit

final class CalendarEditor: NSView {
    weak var screen: CalendarScreen?
    let event: CalendarEvent?
    let manual: Bool, registrationID = UUID().uuidString
    let effective = NSTextField()
    let title = NSTextField(), start = NSDatePicker(), end = NSDatePicker(), expectation = NSTextField()
    let priority = NSButton(checkboxWithTitle:"Prioridad del día", target:nil, action:nil)
    let kind = NSPopUpButton()
    var controls: [CalendarButton] = []
    var message = "", deleting = false
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen, event: CalendarEvent?, draft: CalendarEvent?, manual: Bool = false) {
        self.screen = screen; self.event = event; self.manual = manual; super.init(frame:.zero)
        let value = draft ?? event
        title.stringValue = value?.title ?? ""
        title.placeholderString = "Título del bloque"; title.setAccessibilityLabel("Título del bloque")
        expectation.placeholderString = "Qué quieres terminar"; expectation.setAccessibilityLabel("Qué quieres terminar")
        for (picker,label,date) in [(start,"Inicio",value.flatMap { CalendarDates.parse($0.start) } ?? Date()),(end,"Final",value.flatMap { CalendarDates.parse($0.end) } ?? Date().addingTimeInterval(1800))] {
            picker.datePickerStyle = .textFieldAndStepper; picker.datePickerElements = [.yearMonthDay,.hourMinute]
            picker.dateValue = date; picker.setAccessibilityLabel(label); addSubview(picker)
        }
        effective.placeholderString = "Minutos efectivos"; effective.setAccessibilityLabel("Minutos efectivos confirmados")
        effective.stringValue = String(Int(end.dateValue.timeIntervalSince(start.dateValue)/60))
        for view in [title,expectation,priority,kind,effective] as [NSView] { addSubview(view) }
        effective.isHidden = !manual
        kind.addItems(withTitles:["Profundo","Superficial","No laboral","Ocultar en Deep Work"])
        kind.setAccessibilityLabel("Tipo de actividad · clasificación local de la serie")
        if let event {
            let plan = screen.controller.plans().first { $0.key == event.planKey }
            expectation.stringValue = plan?.expectation ?? ""; priority.state = plan?.priority == true ? .on:.off
            kind.selectItem(at: ["deep","shallow","personal","hidden"].firstIndex(of:screen.controller.workKind(event)) ?? 0)
        }
        if manual { kind.removeAllItems(); kind.addItems(withTitles:["Profundo","Superficial"]) }
        add(manual ? "Registrar":"Guardar") { [weak self] in self?.save() }
        add("Cancelar") { [weak screen] in screen?.closeEditor() }
        add("Eliminar") { [weak self] in self?.remove() }
        add("Empezar este bloque") { [weak self] in self?.startBlock() }
        let readonly = event.map { !$0.ownedWithoutGuests } ?? false
        title.isEnabled = !readonly; start.isEnabled = !readonly; end.isEnabled = !readonly
        controls[0].title = readonly ? "Guardar plan":"Guardar"
        kind.isEnabled = !screen.controller.isSessionActive
        controls[2].isHidden = event == nil || readonly || event?.recurrent == true
        controls[3].isHidden = event == nil || screen.selectedSegment != nil || event.map { ["personal","hidden"].contains(screen.controller.workKind($0)) } == true
        expectation.isHidden = event == nil || screen.selectedSegment != nil; priority.isHidden = expectation.isHidden
        kind.isHidden = screen.selectedSegment != nil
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
        effective.frame = NSRect(x:18,y:286,width:w-36,height:26)
        kind.frame = NSRect(x:18,y:240,width:w-36,height:26)
        for (index,button) in controls.enumerated() { button.frame = NSRect(x:18+CGFloat(index%2)*(w-36)/2,y:bounds.height-76+CGFloat(index/2)*34,width:(w-44)/2,height:28) }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let style=screen?.style else{return}; style.background.setFill(); NSBezierPath(roundedRect:bounds,xRadius:12,yRadius:12).fill()
        style.line.setStroke(); NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12).stroke()
        style.text(manual ? "Registrar trabajo":event == nil ? "Nuevo bloque":"Editar bloque",in:NSRect(x:18,y:15,width:bounds.width-36,height:25),size:17,weight:.medium)
        for (label,y) in [("Título",34.0),("Inicio",76),("Final",128)] { style.text(label,in:NSRect(x:18,y:y,width:100,height:18),size:11,color:style.muted) }
        if manual { style.text("Tiempo efectivo · minutos",in:NSRect(x:18,y:268,width:bounds.width-36,height:18),size:11,color:style.muted) }
        style.text(message,in:NSRect(x:18,y:max(268,bounds.height-118),width:bounds.width-36,height:30),size:11,color:style.muted)
    }
}
