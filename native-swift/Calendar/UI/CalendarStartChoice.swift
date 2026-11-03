import AppKit

/// A protected start decision; the provider is revalidated again when either action commits.
final class CalendarStartChoice: NSView {
    weak var screen: CalendarScreen?
    let event: CalendarEvent, minutes: Int, next: CalendarEvent
    let objective: String?
    let full: CalendarButton, fit: CalendarButton, cancel: CalendarButton
    let heading = NSTextField(wrappingLabelWithString: ""), explanation = NSTextField(wrappingLabelWithString: ""), errorLabel = NSTextField(wrappingLabelWithString: "")
    var error = "" { didSet { errorLabel.stringValue = error } }
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen, event: CalendarEvent, minutes: Int, next: CalendarEvent, objective: String?) {
        self.objective = objective
        self.screen = screen; self.event = event; self.minutes = minutes; self.next = next
        full = CalendarButton("Trabajar \(minutes) min", action: {})
        let formatter = DateFormatter(); formatter.dateFormat = "HH:mm"
        fit = CalendarButton("Hasta las " + (CalendarDates.parse(next.start).map(formatter.string) ?? ""), action: {})
        cancel = CalendarButton("Cancelar", action: {})
        super.init(frame: .zero)
        heading.stringValue = event.title; heading.font = .systemFont(ofSize: 15, weight: .medium)
        heading.maximumNumberOfLines = 3; heading.lineBreakMode = .byWordWrapping; heading.toolTip = event.title
        explanation.stringValue = "Coincide con «\(next.title)». Elige tiempo efectivo o terminar a su hora, incluidas las pausas."
        explanation.font = .systemFont(ofSize: 12); explanation.maximumNumberOfLines = 4
        explanation.lineBreakMode = .byWordWrapping; explanation.toolTip = explanation.stringValue
        errorLabel.font = .systemFont(ofSize: 11)
        for label in [heading, explanation, errorLabel] { label.textColor = screen.style.foreground; addSubview(label) }
        for button in [full, fit, cancel] { button.style = screen.style; addSubview(button) }
        full.handler = { [weak self] in self?.start(limited: false) }
        fit.handler = { [weak self] in self?.start(limited: true) }
        cancel.handler = { [weak screen] in screen?.closeStartChoice() }
    }
    required init?(coder: NSCoder) { fatalError() }
    func start(limited: Bool) {
        guard let screen else { return }
        do {
            let plan = try screen.controller.prepareStart(event, fromSchedule: true, minutes: minutes, until: limited ? next : nil, objective: objective)
            try screen.onStart(plan); screen.closeStartChoice(); screen.onStarted()
        } catch { self.error = error.localizedDescription; needsDisplay = true }
    }
    override func layout() {
        super.layout()
        heading.frame = NSRect(x: 16, y: 16, width: bounds.width-32, height: 52)
        explanation.frame = NSRect(x: 16, y: 76, width: bounds.width-32, height: 62)
        errorLabel.frame = NSRect(x: 16, y: 218, width: bounds.width-32, height: 50)
        full.frame = NSRect(x: 16, y: 142, width: bounds.width - 32, height: 30)
        fit.frame = NSRect(x: 16, y: 180, width: bounds.width - 32, height: 30)
        cancel.frame = NSRect(x: 16, y: bounds.height - 40, width: bounds.width - 32, height: 28)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let style = screen?.style else { return }
        style.background.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        style.line.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()
    }
    override func cancelOperation(_ sender: Any?) { screen?.closeStartChoice() }
}

extension CalendarScreen {
    public func requestStart(_ event: CalendarEvent, minutes: Int? = nil, objective: String? = nil) {
        perform { try startValidated(event, minutes: minutes, objective: objective) }
    }
    func startValidated(_ event: CalendarEvent, minutes: Int? = nil, objective: String? = nil) throws {
            let plan = try controller.prepareStart(event, fromSchedule: true, minutes: minutes, objective: objective)
            controller.refreshUpcoming()
            guard controller.upcoming.status == "ready" else { throw CalendarFailure.unavailable("No se pudo comprobar la siguiente tarea. Actualiza y reintenta.") }
            if let next = controller.nextConflict(minutes: plan.minutes, excluding: event) {
                closeEditor(); closeStartChoice()
                let choice = CalendarStartChoice(screen: self, event: event, minutes: plan.minutes, next: next, objective: objective)
                startChoice = choice; addSubview(choice); layoutControls(); window?.makeFirstResponder(choice.full)
            } else { try onStart(plan); closeEditor(); onStarted() }
    }
    func closeStartChoice() {
        startChoice?.removeFromSuperview(); startChoice = nil
        layoutContextPanel()
        window?.makeFirstResponder(buttons["start-plan"])
    }
}
