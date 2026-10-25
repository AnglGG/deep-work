import AppKit

extension CalendarPreparationView {
    /// The host's main action starts the plan; this variant adds no second CTA.
    public func useInlinePresentation() { inline = true; render(); needsLayout = true }
    public var inlineHeight: CGFloat {
        let focus: CGFloat = controller.preparedEvent == nil ? 0 : 28
        return focus + (controller.overlappingEvent(minutes: controller.durationMinutes) == nil && previousMinutes == nil && !controller.canUndoOverlap && message.isEmpty ? 0 : 56)
    }
    func layoutInline() {
        let focus: CGFloat = controller.preparedEvent == nil ? 0 : 28
        controls[1].frame = NSRect(x: bounds.width - 28, y: 0, width: 28, height: 28)
        controls[3].frame = NSRect(x: 0, y: focus + 24, width: 145, height: 28)
        controls[4].frame = NSRect(x: 147, y: focus + 24, width: bounds.width - 147, height: 28)
        controls[5].frame = controls[4].frame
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
        if let event = controller.overlappingEvent(minutes: controller.durationMinutes) {
            let y: CGFloat = controller.preparedEvent == nil ? 4 : 32
            let format = DateFormatter(); format.dateFormat = "HH:mm"
            let context = "Antes de " + (CalendarDates.parse(event.start).map(format.string) ?? "—") + " · margen 5 min"
            style.text(message.isEmpty ? context : message,
                in: NSRect(x: 0, y: y, width: bounds.width, height: 20), size: 11, color: style.muted)
        } else if !message.isEmpty {
            style.text(message, in: NSRect(x: 0, y: controller.preparedEvent == nil ? 4 : 32,
                width: bounds.width, height: 20), size: 11, color: style.muted)
        }
    }
}
