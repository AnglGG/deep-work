import AppKit

@MainActor final class YouTubeRow: NSView, NSTextFieldDelegate {
    let id: String
    let controller: UISoundController
    let select = SoundButton(), actions = SoundButton()
    let subtitle = NSTextField(labelWithString: "")
    let rename = SoundButton(), remove = SoundButton(), save = SoundButton(), cancel = SoundButton()
    var onEditingChange: (() -> Void)?, onRemoved: (() -> Void)?
    let edit = NSTextField()
    var expanded = false, active = false
    var tagIndex = 0
    init(id: String, controller: UISoundController) {
        self.id = id; self.controller = controller
        super.init(frame: .zero)
        identifier = .init(id)
        for (button, title, selector) in [(select, "", #selector(selectSource)), (actions, "Más", #selector(showActions)),
            (rename, "Renombrar", #selector(beginRename)), (remove, "Eliminar", #selector(deleteSource)),
            (save, "Guardar", #selector(commitRename)), (cancel, "Cancelar", #selector(cancelRename))] {
            button.title = title; button.font = .systemFont(ofSize: 11); button.target = self
            button.plain = true
            button.action = selector; button.bezelStyle = .inline; addSubview(button)
        }
        select.alignment = .left; select.lineBreakMode = .byTruncatingTail
        actions.setAccessibilityLabel("Acciones del elemento")
        subtitle.font = .systemFont(ofSize: 11); subtitle.textColor = .secondaryLabelColor; addSubview(subtitle)
        edit.usesSingleLineMode = true; edit.cell?.wraps = false; edit.cell?.isScrollable = true
        edit.lineBreakMode = .byClipping
        edit.setAccessibilityLabel("Nombre del elemento")
        edit.delegate = self; edit.font = .systemFont(ofSize: 12); addSubview(edit)
        rename.isHidden = true; remove.isHidden = true; edit.isHidden = true
        save.isHidden = true; cancel.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("Use init(id:controller:)") }
    override var isFlipped: Bool { true }
    func update(title: String, subtitle text: String, active: Bool) {
        select.title = title; select.toolTip = title; subtitle.stringValue = text; self.active = active
        select.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        select.frame = NSRect(x: 6, y: 3, width: bounds.width - 40, height: 22)
        subtitle.frame = NSRect(x: 8, y: 27, width: bounds.width - 40, height: 14)
        actions.frame = NSRect(x: bounds.width - 32, y: 10, width: 32, height: 28)
        rename.frame = NSRect(x: 4, y: 23, width: 90, height: 24)
        remove.frame = NSRect(x: 100, y: 23, width: 80, height: 24)
        edit.frame = NSRect(x: 4, y: 3, width: bounds.width - 8, height: 24)
        save.frame = NSRect(x: 4, y: 29, width: 68, height: 22)
        cancel.frame = NSRect(x: 76, y: 29, width: 74, height: 22)
    }
    override func draw(_ dirtyRect: NSRect) {
        if active {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSColor(srgbRed: dark ? 17/255 : 250/255, green: dark ? 17/255 : 250/255, blue: dark ? 17/255 : 250/255, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 1, y: 3, width: bounds.width - 36, height: bounds.height - 8), xRadius: 8, yRadius: 8).fill(); NSColor.labelColor.setFill(); NSRect(x: 0, y: 4, width: 1, height: bounds.height - 9).fill() }
        NSColor.separatorColor.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
    override func mouseDown(with event: NSEvent) {
        guard edit.isHidden, !expanded, select.isEnabled else { return }
        window?.makeFirstResponder(select)
        selectSource()
    }
    func perform(_ action: () throws -> Void) {
        do { try action() } catch { controller.report(error) }
    }
    @objc func selectSource() { perform { try controller.selectSource(id) } }
    @objc func showActions() {
        expanded.toggle(); rename.isHidden = !expanded; remove.isHidden = !expanded; subtitle.isHidden = expanded
    }
    @objc func deleteSource() { perform { try controller.remove(id); onRemoved?() } }
}
