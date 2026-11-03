import AppKit

/// Local review controls use the same plan and session identities as the timeline.
final class CalendarDaySummary: NSView, NSMenuDelegate {
    weak var screen: CalendarScreen?
    var signature = ""
    var handlers: [NSPopUpButton: () -> Void] = [:]
    var trackingMenu = false
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen) { self.screen = screen; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    func reload() {
        guard let screen, !trackingMenu else { return }
        let plans = screen.displayedPlans, range = screen.controller.range
        let segments = screen.controller.segmentEntries(plans: plans).filter { (CalendarDates.parse($0.event.end) ?? .distantPast) > range.start && (CalendarDates.parse($0.event.start) ?? .distantFuture) < range.end }
        let stamp = "\(bounds.width)-\(screen.style.dark)-" + plans.map { "\($0.key):\($0.event.title):\($0.outcome ?? ""):\($0.elapsedMs):\($0.isOpen):\($0.changedExternally)" }.joined() + segments.map { "\($0.sessionID):\($0.plannedKey ?? ""):\($0.version)" }.joined()
        guard stamp != signature else { return }; signature = stamp
        let focusedID = (window?.firstResponder as? NSView)?.identifier
        subviews.forEach { $0.removeFromSuperview() }; handlers = [:]
        let width = max(200, bounds.width - 24)
        var y: CGFloat = 10
        func label(_ text: String, secondary: Bool = false, height: CGFloat = 24) {
            let view = NSTextField(wrappingLabelWithString: text)
            view.font = .systemFont(ofSize: secondary ? 12 : 14, weight: secondary ? .regular : .medium)
            view.textColor = secondary ? screen.style.muted : screen.style.foreground
            let measured = max(height, ceil(view.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 2000)).height))
            view.frame = NSRect(x: 12, y: y, width: width, height: measured); view.toolTip = text
            addSubview(view); y += measured + 4
        }
        let completed = plans.filter { $0.outcome == "complete" }.count, opened = plans.filter { $0.isOpen && $0.outcome != "complete" }.count
        label("Hechos: \(completed) · Abiertos: \(opened) · Pendientes: \(plans.count - completed - plans.filter { $0.isOpen && $0.outcome != "complete" }.count)", height: 36)
        if plans.isEmpty { label("Sin bloques previstos para este día.", secondary: true) }
        for plan in plans {
            label(plan.event.title, height: 36)
            let minutes = screen.controller.plannedMinutes(plan.event) ?? 0
            let status = ["complete": "Hecho", "partial": "Parcial", "missed": "No hecho"][plan.outcome ?? ""] ?? (plan.isOpen ? "Abierto" : plan.elapsedMs == 0 ? "Sin registrar" : "Pendiente")
            label("\(status) · \(minutes) min previstos · \(CalendarFormat.duration(plan.elapsedMs)) efectivos" + (plan.changedExternally ? " · Plan original conservado" : ""), secondary: true, height: 36)
            let popup = NSPopUpButton(frame: NSRect(x: 12, y: y, width: min(160, width), height: 28))
            popup.addItems(withTitles: ["Sin revisar", "Completado", "Parcial", "No hecho"])
            popup.selectItem(at: ["", "complete", "partial", "missed"].firstIndex(of: plan.outcome ?? "") ?? 0)
            popup.setAccessibilityLabel("Resultado de \(plan.event.title)")
            popup.identifier = NSUserInterfaceItemIdentifier("outcome:\(plan.key)")
            addPopup(popup) { [weak screen, weak popup] in
                guard let screen, let popup else { return }
                screen.perform { try screen.controller.updatePlan(plan.event, outcome: [nil, "complete", "partial", "missed"][popup.indexOfSelectedItem], clearOutcome: popup.indexOfSelectedItem == 0) }
            }
            let edit = CalendarButton("Ver bloque") { [weak screen] in screen?.openEditor(plan.current ?? plan.event) }
            edit.identifier = NSUserInterfaceItemIdentifier("edit:\(plan.key)")
            edit.style = screen.style; edit.frame = NSRect(x: 184, y: y, width: max(90, width-172), height: 28); addSubview(edit)
            y += 46
        }
        label("Sesiones y vínculos", height: 28)
        if segments.isEmpty { label("Sin trabajo registrado. Puedes añadirlo desde Registrar trabajo.", secondary: true, height: 42) }
        let grouped = Dictionary(grouping: segments, by: \.sessionID)
        for id in grouped.keys.sorted() {
            guard let entries = grouped[id], let entry = entries.first else { continue }
            label(entry.event.title, height: 36)
            label("\(CalendarFormat.duration(entries.reduce(0) { $0 + $1.elapsedMs })) efectivos" + (entry.plannedKey == nil ? " · Fuera del plan" : " · Vinculado"), secondary: true)
            let popup = NSPopUpButton(frame: NSRect(x: 12, y: y, width: width, height: 28))
            popup.addItems(withTitles: ["Sin vínculo"] + plans.map { $0.event.title })
            let outside = entry.plannedKey != nil && !plans.contains { $0.key == entry.plannedKey }
            if outside { popup.addItem(withTitle: "Vinculado a un plan de otro día") }
            popup.selectItem(at: outside ? plans.count+1 : plans.firstIndex { $0.key == entry.plannedKey }.map { $0 + 1 } ?? 0)
            popup.setAccessibilityLabel("Asociar \(entry.event.title) a un bloque previsto")
            popup.identifier = NSUserInterfaceItemIdentifier("session:\(id)")
            addPopup(popup) { [weak screen, weak popup] in
                guard let screen, let popup else { return }
                guard popup.indexOfSelectedItem <= plans.count else { return }
                screen.perform { try screen.controller.associate(sessionID: id, with: popup.indexOfSelectedItem == 0 ? nil : plans[popup.indexOfSelectedItem-1].event, expectedPlanKey: entry.plannedKey) }
            }
            y += 48
        }
        frame.size.height = y + 12
        if let focusedID, let control = subviews.first(where: { $0.identifier == focusedID }) { window?.makeFirstResponder(control) }
    }
    func addPopup(_ popup: NSPopUpButton, handler: @escaping () -> Void) {
        handlers[popup] = handler; popup.target = self; popup.action = #selector(changed(_:)); popup.menu?.delegate = self; addSubview(popup)
    }
    func menuWillOpen(_ menu: NSMenu) { trackingMenu = true }
    func menuDidClose(_ menu: NSMenu) {
        trackingMenu = false
        DispatchQueue.main.async { [weak self] in self?.screen?.render() }
    }
    @objc func changed(_ popup: NSPopUpButton) { handlers[popup]?() }
}
