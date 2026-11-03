import AppKit

extension CalendarScreen {
    func openEditor(_ event: CalendarEvent?, segment: CalendarSegmentEntry? = nil, draft: CalendarEvent? = nil, manual: Bool = false) {
        guard editor == nil else { return }; let event = segment == nil ? (event.flatMap { value in plansByKey[value.planKey].flatMap { $0.event == value && $0.changedExternally ? $0.current : nil } } ?? event) : event
        selected = event; selectedSegment = segment
        let view = CalendarEditor(screen:self,event:event,draft:draft,manual:manual); editor = view; addSubview(view); render()
        window?.makeFirstResponder(view.rows.first { $0.1.isEnabled }?.1 ?? view.controls[1])
    }
}
extension CalendarEditor {
    func save() {
        guard let screen, screen.selectedSegment?.open != true else{return}
        do {
            let a = CalendarDates.text(start.dateValue), b = CalendarDates.text(end.dateValue)
            if !expectation.isHidden, expectation.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).count > 180 {
                throw CalendarFailure.invalid("Describe el resultado en un máximo de 180 caracteres.")
            }
            if let event, screen.selectedSegment == nil { try screen.controller.validateCurrent(event) }
            if manual {
                guard let minutes = Double(effective.stringValue.replacingOccurrences(of:",",with:".")), minutes > 0 else { throw CalendarFailure.invalid("Indica los minutos efectivos.") }
                try screen.controller.registerWork(id:registrationID,start:a,end:b,kind:["deep","shallow"][max(0,kind.indexOfSelectedItem)],title:title.stringValue,elapsedMs:minutes*60000)
            } else if let segment = screen.selectedSegment { try screen.controller.editSegment(segment,title:title.stringValue,start:a,end:b) }
            else if let event, event.ownedWithoutGuests, event.title != title.stringValue || !CalendarDates.same(event.start,a) || !CalendarDates.same(event.end,b) {
                self.event = try screen.controller.edit(event,title:title.stringValue,start:a,end:b); externalSaved = true
            }
            else if event == nil { _ = try screen.controller.create(title:title.stringValue,start:a,end:b,kind:["deep","shallow","personal","hidden"][max(0,kind.indexOfSelectedItem)]) }
            if let event = self.event, screen.selectedSegment == nil {
                try screen.controller.updatePlan(event,priority:priority.state == .on,expectation:expectation.stringValue,outcome:outcome.indexOfSelectedItem == initialOutcomeIndex ? nil : [nil,"complete","partial","missed"][max(0,outcome.indexOfSelectedItem)],clearOutcome:outcome.indexOfSelectedItem == 0 && initialOutcomeIndex != 0,kind:screen.controller.isSessionActive ? nil:["deep","shallow","personal","hidden"][max(0,kind.indexOfSelectedItem)])
            }
            screen.closeEditor()
            if manual { screen.revealRegisteredWork(registrationID) }
        } catch { message=(externalSaved ? "Título y horario guardados en Calendario. Faltan los datos locales; vuelve a Guardar. ":"")+error.localizedDescription; needsDisplay=true; screen.render() }
    }
    func remove() {
        guard let screen, let event else{return}
        if !deleting { deleting=true; controls[2].title="Confirmar"; controls[2].setAccessibilityLabel("Confirmar eliminación"); message="Confirma eliminar este bloque. Después puedes deshacer."; screen.layoutEditor(); return }
        do {
            if let segment=screen.selectedSegment { try screen.controller.editSegment(segment,title:event.title,start:event.start,end:event.end,deleting:true) }
            else { try screen.controller.delete(event) }
            screen.closeEditor()
        } catch { message=error.localizedDescription; needsDisplay=true; screen.render() }
    }
    func startBlock() {
        guard let screen, let event else{return}
        do {
            guard title.stringValue == event.title, CalendarDates.same(CalendarDates.text(start.dateValue),event.start), CalendarDates.same(CalendarDates.text(end.dateValue),event.end),
                  ["deep","shallow","personal","hidden"][max(0,kind.indexOfSelectedItem)] == screen.controller.workKind(event) else { throw CalendarFailure.invalid("Guarda los cambios antes de empezar el bloque.") }
            try screen.startValidated(event) }
        catch { message=error.localizedDescription; screen.layoutEditor() }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { screen?.closeEditor(); return }
        if event.modifierFlags.contains(.command), event.keyCode == 36 { save(); return }
        super.keyDown(with:event)
    }
}
