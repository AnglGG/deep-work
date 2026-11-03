import AppKit

final class CalendarEditor: CalendarPopover, NSTextFieldDelegate {
    weak var screen: CalendarScreen?
    var event: CalendarEvent?
    let manual: Bool, registrationID = UUID().uuidString
    let effective = CalendarTextField()
    let title = CalendarTextField(), start = NSDatePicker(), end = NSDatePicker(), expectation = CalendarTextField()
    let priority = NSButton(checkboxWithTitle:"Prioridad del día", target:nil, action:nil)
    let kind = NSPopUpButton(), outcome = NSPopUpButton()
    var controls: [CalendarButton] = []
    let viewport = NSScrollView(), body = CalendarEditorBody()
    var labels: [NSTextField] = []
    var initialOutcomeIndex = 0
    var message = "", deleting = false, followsInterval = true, externalSaved = false
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen, event: CalendarEvent?, draft: CalendarEvent?, manual: Bool = false) {
        self.screen = screen; self.event = event; self.manual = manual; super.init(frame:.zero)
        let value = draft ?? event
        title.stringValue = value?.title ?? ""
        for field in [title,expectation] { field.cell?.usesSingleLineMode = true; field.cell?.isScrollable = true; field.lineBreakMode = .byTruncatingTail }
        title.placeholderString = "Título del bloque"; title.setAccessibilityLabel("Título del bloque")
        expectation.placeholderString = "Qué quieres terminar"; expectation.setAccessibilityLabel("Qué quieres terminar")
        for (picker,label,date) in [(start,"Inicio",value.flatMap { CalendarDates.parse($0.start) } ?? Date()),(end,"Final",value.flatMap { CalendarDates.parse($0.end) } ?? Date().addingTimeInterval(1800))] {
            picker.datePickerStyle = .textFieldAndStepper; picker.datePickerElements = [.yearMonthDay,.hourMinute]
            picker.target = self; picker.action = #selector(intervalChanged); picker.isContinuous = true
            picker.dateValue = date; picker.setAccessibilityLabel(label); addSubview(picker)
        }
        effective.delegate = self
        effective.placeholderString = "Minutos efectivos"; effective.setAccessibilityLabel("Minutos efectivos confirmados")
        effective.stringValue = String(Int(end.dateValue.timeIntervalSince(start.dateValue)/60))
        for view in [title,expectation,priority,kind,effective,outcome] as [NSView] { addSubview(view) }
        effective.isHidden = !manual
        kind.addItems(withTitles:["Profundo","Superficial","No laboral","Ocultar en Deep Work"])
        if event == nil { kind.removeItem(at:3) }
        kind.setAccessibilityLabel("Tipo de actividad · clasificación local de la serie")
        outcome.addItems(withTitles:["Por revisar","Completado","Parcial","No hecho"])
        outcome.setAccessibilityLabel("Resultado guardado al confirmar")
        if let event {
            let plan = screen.controller.plans().first { $0.key == event.planKey }
            outcome.selectItem(at: ["", "complete", "partial", "missed"].firstIndex(of:plan?.outcome ?? "") ?? 0)
            initialOutcomeIndex = outcome.indexOfSelectedItem
            expectation.stringValue = plan?.expectation ?? ""; priority.state = plan?.priority == true ? .on:.off
            kind.selectItem(at: ["deep","shallow","personal","hidden"].firstIndex(of:screen.controller.workKind(event)) ?? 0)
        }
        if manual { kind.removeAllItems(); kind.addItems(withTitles:["Profundo","Superficial"]) }
        add(manual ? "Registrar":"Guardar") { [weak self] in self?.save() }
        add("Cancelar") { [weak screen] in screen?.closeEditor() }
        add("Eliminar") { [weak self] in self?.remove() }
        add("Empezar este bloque") { [weak self] in self?.startBlock() }
        controls[0].keyEquivalent = "\r"; controls[0].keyEquivalentModifierMask = .command
        controls[1].keyEquivalent = "\u{1b}"; controls[1].keyEquivalentModifierMask = []
        let readonly = event.map { !$0.ownedWithoutGuests } ?? false
        title.isEnabled = !readonly; start.isEnabled = !readonly; end.isEnabled = !readonly
        if !manual { controls[0].title = readonly ? "Guardar plan":"Guardar" }
        kind.isEnabled = manual || event == nil || !screen.controller.isSessionActive
        controls[3].isEnabled = !screen.controller.isSessionActive
        controls[3].toolTip = screen.controller.isSessionActive ? "Termina la sesión actual para empezar otro bloque.":nil
        controls[2].isHidden = event == nil || readonly || event?.recurrent == true
        controls[3].isHidden = event == nil || screen.selectedSegment != nil || event.map { ["personal","hidden"].contains(screen.controller.workKind($0)) } == true
        expectation.isHidden = event == nil || screen.selectedSegment != nil; priority.isHidden = expectation.isHidden
        kind.isHidden = screen.selectedSegment != nil
        outcome.isHidden = expectation.isHidden
        if let event, let minutes = screen.controller.plannedMinutes(event) ?? screen.controller.plannedMinutes(event, now:CalendarDates.parse(event.start)) { controls[3].title = "Empezar · \(minutes) min" }
        configureBody()
        if readonly { message = "Título y horario de solo lectura. Puedes editar los datos locales del plan." }
        if screen.selectedSegment?.open == true {
            [title,start,end].forEach { $0.isEnabled = false }; controls[0].isEnabled = false; controls[2].isHidden = true
            message = "Tramo en curso. Pausa la sesión antes de editarlo."
        }
        controls[0].emphasized = true; controls[2].plain = true; controls[3].plain = true
        configureFocus()
    }
    required init?(coder:NSCoder) { fatalError() }
    func add(_ title: String, action:@escaping ()->Void) {
        let button = CalendarButton(title,action:action); button.style = screen!.style; controls.append(button); addSubview(button)
    }

}
