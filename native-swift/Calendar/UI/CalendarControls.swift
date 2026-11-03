import AppKit

extension CalendarScreen {
    func button(_ key: String, _ title: String, _ action: @escaping () -> Void) {
        let control = CalendarButton(title, action: action); control.style = style; control.identifier = NSUserInterfaceItemIdentifier(key)
        buttons[key] = control; addSubview(control)
    }
    func buildControls() {
        button("summary", "Resumen del día") { [weak self] in self?.toggleSummary() }
        button("start-plan", "Empezar") { [weak self] in
            guard let self, let event = selected, selectedSegment == nil else { return }; requestStart(event)
        }
        button("edit-plan", "Editar") { [weak self] in
            guard let self, let event = selected else { return }; openEditor(event, segment: selectedSegment)
        }

        button("previous", "‹") { [weak self] in self?.navigate(-1) }
        button("next", "›") { [weak self] in self?.navigate(1) }
        button("today", "Hoy") { [weak self] in guard let self else { return }; dismissContext(restoreFocus: false, animated: false); controller.setRange(presentationNow(), week: controller.week); refresh() }
        button("day", "Día") { [weak self] in self?.setWeek(false) }
        button("week", "Semana") { [weak self] in self?.setWeek(true) }
        button("choose", "Elegir") { [weak self] in
            guard let self, let plan=controller.plans().first(where:{!$0.priority}) ?? controller.plans().first else{return}
            openEditor(plan.event)
        }
        button("register", "Registrar trabajo") { [weak self] in self?.registerWork() }
        button("new", "Nuevo bloque") { [weak self] in self?.openEditor(nil) }
        button("calendars", "Calendarios") { [weak self] in self?.showCalendars() }
        button("refresh", "Actualizar") { [weak self] in guard let self else { return }; self.perform { try self.onRefresh(); self.refresh() } }
        button("undo", "Deshacer") { [weak self] in guard let self else { return }; perform { try self.controller.undo() } }
        for (key,title) in [("complete","Completado"),("partial","Parcial"),("missed","No hecho"),("review","Por revisar")] {
            button(key,title) { [weak self] in self?.outcome(key) }
        }
        button("keep", "Mantener lo del Calendario") { [weak self] in self?.resolve(true) }
        button("apply", "Aplicar lo de Deep Work") { [weak self] in self?.resolve(false) }
    }
    func toggleSummary() {
        dismissContext(restoreFocus: false, animated: false)
        if daySummary != nil { summaryScroll.removeFromSuperview(); daySummary = nil }
        else {
            if controller.week { controller.setRange(controller.range.start, week: false); controller.refreshSchedule() }
            let summary = CalendarDaySummary(screen: self); daySummary = summary
            summaryScroll.documentView = summary; summaryScroll.hasVerticalScroller = true; summaryScroll.drawsBackground = false
            addSubview(summaryScroll)
        }
        render()
    }
    func navigate(_ count: Int) { dismissContext(restoreFocus: false, animated: false); controller.shiftRange(count); refresh() }
    func setWeek(_ week: Bool) { dismissContext(restoreFocus: false, animated: false); controller.setRange(controller.range.start, week: week, wide: bounds.width >= 740); refresh() }
    func outcome(_ value: String) {
        guard let event = reviewPlan?.event, selectedSegment == nil else { return }
        perform { try controller.updatePlan(event, outcome: value == "review" ? nil : value, clearOutcome: value == "review") }
    }
    func resolve(_ keep: Bool) {
        perform {
            if let conflict = controller.syncConflicts.first { try controller.resolveSyncConflict(conflict, keepCalendar: keep); try controller.synchronize() }
            else if keep { controller.dismissConflict() } else { try controller.retryConflict() }
        }
    }
    func showCalendars() {
        chooser?.removeFromSuperview()
        let view = CalendarChooser(screen: self); chooser = view; addSubview(view); layoutControls()
    }
}
