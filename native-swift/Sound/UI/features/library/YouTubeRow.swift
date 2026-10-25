import AppKit

@MainActor final class YouTubeRow: NSView, NSTextFieldDelegate {
    let id: String
    let controller: UISoundController
    let select = SoundButton(), actions = SoundButton()
    let subtitle = NSTextField(labelWithString: "")
    let rename = SoundButton(), remove = SoundButton(), save = SoundButton(), cancel = SoundButton()
    var onEditingChange: (() -> Void)?, onRemoved: (() -> Void)?
    let edit = SoundField()
    let detail = SoundField(labelWithString: "")
    var link = "" { didSet { detail.stringValue = link; detail.toolTip = link } }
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
            button.plain = true; button.focusRingType = .none
            button.action = selector; button.bezelStyle = .inline; addSubview(button)
        }
        actions.symbol = "ellipsis"
        select.multiline = true
        detail.isSelectable = true; detail.delegate = self; detail.isHidden = true
        detail.font = .systemFont(ofSize: 11); detail.lineBreakMode = .byTruncatingMiddle
        detail.setAccessibilityLabel("Enlace guardado"); addSubview(detail)
        select.alignment = .left; select.lineBreakMode = .byTruncatingTail
        actions.setAccessibilityLabel("Acciones del elemento")
        subtitle.identifier = .init("youtube-row-status")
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
        select.title = title; select.toolTip = title; select.setAccessibilityLabel(title); subtitle.stringValue = text; self.active = active
        select.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let titleWidth = select.title.size(withAttributes: [.font: select.font ?? .systemFont(ofSize: 12)]).width
        let oneLine = titleWidth <= bounds.width - 52
        select.frame = NSRect(x: 6, y: oneLine ? 13 : 3, width: bounds.width - 40, height: oneLine ? 20 : 40)
        subtitle.frame = NSRect(x: 8, y: oneLine ? 34 : 44, width: bounds.width - 40, height: 14)
        actions.frame = NSRect(x: bounds.width - 32, y: 16, width: 32, height: 28)
        detail.frame = NSRect(x: 8, y: 3, width: bounds.width - 46, height: 24)
        rename.frame = NSRect(x: 4, y: 32, width: 90, height: 24)
        remove.frame = NSRect(x: 100, y: 32, width: 80, height: 24)
        edit.frame = NSRect(x: 4, y: 3, width: bounds.width - 8, height: 24)
        save.frame = NSRect(x: 4, y: 29, width: 68, height: 22)
        cancel.frame = NSRect(x: 76, y: 29, width: 74, height: 22)
    }
    override func draw(_ dirtyRect: NSRect) {
        if active {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSColor(srgbRed: dark ? 17/255 : 250/255, green: dark ? 17/255 : 250/255, blue: dark ? 17/255 : 250/255, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 1, y: 3, width: bounds.width - 36, height: bounds.height - 8), xRadius: 8, yRadius: 8).fill(); NSColor.labelColor.setFill(); NSRect(x: 0, y: 4, width: 1, height: bounds.height - 9).fill() }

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
        expanded.toggle(); rename.isHidden = !expanded; remove.isHidden = !expanded
        subtitle.isHidden = expanded; select.isHidden = expanded; detail.isHidden = !expanded
        actions.setAccessibilityExpanded(expanded)
    }
    @objc func deleteSource() { perform { try controller.remove(id); onRemoved?() } }
}
