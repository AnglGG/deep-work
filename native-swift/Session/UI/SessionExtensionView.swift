import AppKit

final class SessionExtensionView: NSView {
    weak var screen: SessionScreen?
    let title = NSTextField(wrappingLabelWithString: "Tiempo terminado"), detail = NSTextField(wrappingLabelWithString: "")
    let minutes = NSTextField(), warning = NSTextField(wrappingLabelWithString: "")
    let done = SessionButton("Listo", action: {}), five = SessionButton("+5 min", action: {}), fifteen = SessionButton("+15 min", action: {})
    let custom = SessionButton("Otra duración", action: {}), confirm = SessionButton("Ampliar", action: {})
    var recordID: String?, confirmedWarning = ""
    override var isFlipped: Bool { true }
    init(screen: SessionScreen) {
        self.screen = screen; super.init(frame: .zero)
        for view in [title, detail, minutes, warning, done, five, fifteen, custom, confirm] { addSubview(view) }
        title.font = .systemFont(ofSize: 17, weight: .medium); detail.font = .systemFont(ofSize: 13)
        warning.font = .systemFont(ofSize: 12)
        minutes.placeholderString = "Minutos adicionales"; minutes.setAccessibilityLabel("Minutos adicionales, de 1 a 1440")
        minutes.stringValue = "25"; minutes.isHidden = true; confirm.isHidden = true
        done.invoke = { [weak screen] in screen?.dismissExtension() }
        five.invoke = { [weak self] in self?.extend(5) }; fifteen.invoke = { [weak self] in self?.extend(15) }
        custom.invoke = { [weak self] in
            guard let self else { return }; minutes.isHidden = false; confirm.isHidden = false; window?.makeFirstResponder(minutes)
        }
        confirm.invoke = { [weak self] in
            guard let self else { return }
            guard let value = Int(minutes.stringValue), (1...1440).contains(value) else { warning.stringValue = "Indica entre 1 y 1440 minutos."; return }
            extend(value)
        }
        done.keyEquivalent = "\r"; done.keyEquivalentModifierMask = []
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func extend(_ value: Int) {
        guard let screen, let id = recordID else { return }
        let warningText = screen.extensionWarning?(value) ?? ""
        if !warningText.isEmpty && confirmedWarning != "\(value):\(warningText)" {
            warning.stringValue = warningText + " Pulsa de nuevo para ampliar."
            confirmedWarning = "\(value):\(warningText)"; return
        }
        do { try screen.commands.extend(recordID: id, minutes: value); screen.dismissExtension() }
        catch { warning.stringValue = "No se pudo ampliar. El trabajo sigue guardado. Comprueba la duración y reintenta." }
    }
    func applyAppearance(_ dark: Bool) {
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for button in [done, five, fifteen, custom, confirm] { button.dark = dark; button.capsule = true }
        for label in [title, detail, warning] { label.textColor = SessionStyle.color(dark ? 0.93 : 0.09) }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        SessionStyle.color(screen?.dark == true ? 0.067 : 0.98).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        SessionStyle.color(screen?.dark == true ? 0.2 : 0.8).setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()
    }
    override func layout() {
        super.layout()
        let width = bounds.width - 32
        title.frame = NSRect(x: 16, y: 16, width: width, height: 24)
        detail.frame = NSRect(x: 16, y: 46, width: width, height: 48)
        five.frame = NSRect(x: 16, y: 100, width: 90, height: 30)
        fifteen.frame = NSRect(x: 112, y: 100, width: 90, height: 30)
        custom.frame = NSRect(x: 208, y: 100, width: width-192, height: 30)
        minutes.frame = NSRect(x: 16, y: 142, width: width-100, height: 26)
        confirm.frame = NSRect(x: bounds.width-100, y: 142, width: 84, height: 28)
        warning.frame = NSRect(x: 16, y: 180, width: width, height: 64)
        done.frame = NSRect(x: 16, y: 254, width: width, height: 30)
    }
    override func cancelOperation(_ sender: Any?) { screen?.dismissExtension() }
}
extension SessionScreen {
    func dismissExtension() {
        extensionView.isHidden = true; extensionView.recordID = nil
        completionID = nil; completionExpires = nil; message = ""; refresh()
        window?.makeFirstResponder(buttons[reading.snapshot().active == nil ? "start" : "pause"])
    }
}
