import AppKit

extension CalendarPreparationView {
    /// The host's main action starts the plan; this variant adds no second CTA.
    public func useInlinePresentation() { inline = true; render(); needsLayout = true }
    public var inlineHeight: CGFloat {
        let focus: CGFloat = controller.preparedEvent == nil ? 0 : 28
        return focus + (controller.canUndoOverlap ? 28 : 0)
    }
    func layoutInline() {
        let focus: CGFloat = controller.preparedEvent == nil ? 0 : 28
        controls[1].frame = NSRect(x: bounds.width - 28, y: 0, width: 28, height: 28)
        controls[3].frame = .zero; controls[4].frame = .zero
        controls[5].frame = NSRect(x: max(0, bounds.width-100), y: focus, width: 100, height: 28)
    }

    func adjustmentContext(_ event: CalendarEvent) -> String {
        let format = DateFormatter(); format.dateFormat = "HH:mm"
        return "Antes de " + (CalendarDates.parse(event.start).map(format.string) ?? "—") + " · margen 5 min"
    }
    func drawInline() {
        if let event = controller.preparedEvent {
            style.soft.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width, height: 28), xRadius: 8, yRadius: 8).fill()
            let format = DateFormatter(); format.dateFormat = "HH:mm"
            let end = CalendarDates.parse(event.end).map(format.string) ?? "—"
            style.text("🎯 Bloque del calendario · hasta " + end,
                in: NSRect(x: 10, y: 6, width: bounds.width - 42, height: 18), size: 11)
        }
    }
}
