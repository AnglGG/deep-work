import AppKit

final class ActiveSessionEditor: NSView {
    let objective = NSTextField(), note = NSTextField()
    let kind = NSSegmentedControl(labels: ["Profundo", "Superficial"], trackingMode: .selectOne, target: nil, action: nil)
    let save = NSButton(title: "Guardar", target: nil, action: nil)
    let cancel = NSButton(title: "Cancelar", target: nil, action: nil)
    let error = NSTextField(labelWithString: "")
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?
    var dark = false { didSet {
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        needsDisplay = true
    } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        for (field, placeholder) in [(objective, "Objetivo (opcional)"), (note, "Nota (opcional)")] {
            field.placeholderString = placeholder; field.setAccessibilityLabel(placeholder); addSubview(field)
        }
        kind.setAccessibilityLabel("Tipo de sesión"); addSubview(kind)
        save.target = self; save.action = #selector(saveClicked)
        cancel.target = self; cancel.action = #selector(cancelClicked)
        addSubview(save); addSubview(cancel); addSubview(error)
        error.textColor = .systemRed; error.font = .systemFont(ofSize: 11)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        SessionStyle.color(dark ? 0.14 : 0.97).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        SessionStyle.color(dark ? 0.3 : 0.8).setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()
        SessionStyle.text("Editar sesión", in: NSRect(x: 20, y: 16, width: bounds.width - 40, height: 24),
            size: 15, color: SessionStyle.color(dark ? 0.93 : 0.09))
    }
    override func layout() {
        super.layout()
        let width = bounds.width - 40
        objective.frame = NSRect(x: 20, y: 52, width: width, height: 26)
        kind.frame = NSRect(x: 20, y: 91, width: width, height: 26)
        note.frame = NSRect(x: 20, y: 130, width: width, height: 26)
        error.frame = NSRect(x: 20, y: 166, width: width, height: 30)
        cancel.frame = NSRect(x: bounds.width - 184, y: 220, width: 80, height: 28)
        save.frame = NSRect(x: bounds.width - 100, y: 220, width: 80, height: 28)
    }
    @objc private func saveClicked() { onSave?() }
    @objc private func cancelClicked() { onCancel?() }
}
