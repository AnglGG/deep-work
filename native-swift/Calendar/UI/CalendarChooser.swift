import AppKit

final class CalendarChooser: NSView {
    weak var screen: CalendarScreen?
    let enabled = NSButton(checkboxWithTitle: "Guardar en Calendario", target: nil, action: nil)
    let destination = NSPopUpButton(), status = NSTextField(wrappingLabelWithString: "")
    /// The composition's note under the status, between it and «Destino de escritura»; nil: none.
    let note: NSTextField?
    /// How far the note pushed «Destino de escritura» and the list down (set by `layout`).
    var shift: CGFloat = 0
    let scroll = NSScrollView(), list = NSView()
    var visible: [NSButton] = [], options: [CalendarOption] = []
    var buttons: [CalendarButton] = []
    var draftIDs: Set<String>, draftDestination: String
    var message = "", requesting = false
    let onDismiss: (() -> Void)?
    override var isFlipped: Bool { true }
    init(screen: CalendarScreen, note: String? = nil, onDismiss: (() -> Void)? = nil) {
        self.screen = screen; self.onDismiss = onDismiss
        self.note = note.map { NSTextField(wrappingLabelWithString: $0) }
        draftIDs = Set(screen.controller.settings.visibleIDs); draftDestination = screen.controller.settings.destination
        super.init(frame: .zero)
        enabled.state = screen.controller.settings.enabled ? .on : .off
        destination.setAccessibilityLabel("Destino de escritura")
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        for view in [enabled, destination, status, scroll] { addSubview(view) }
        if let note = self.note { note.font = .systemFont(ofSize: 11); note.setAccessibilityLabel(note.stringValue); addSubview(note) }
        let save = CalendarButton("Guardar") { [weak self] in self?.save() }
        let allow = CalendarButton("Solicitar acceso") { [weak self] in self?.requestAccess() }
        let close = CalendarButton("Cancelar") { [weak self] in self?.dismiss() }
        buttons = [save, allow, close]
        for button in buttons { button.style = screen.style; addSubview(button) }
        reloadOptions()
    }
    required init?(coder: NSCoder) { fatalError() }
    func captureDraft() {
        for (option, button) in zip(options, visible) {
            if button.state == .on { draftIDs.insert(option.id) } else { draftIDs.remove(option.id) }
        }
        if let id = destination.selectedItem?.representedObject as? String { draftDestination = id }
    }
    func reloadOptions() {
        guard let screen else { return }
        do { options = try screen.controller.settingsCalendars() }
        catch { options = []; message = error.localizedDescription }
        destination.removeAllItems()
        for option in options.filter(\.writable) {
            destination.addItem(withTitle: option.title); destination.lastItem?.representedObject = option.id
        }
        destination.selectItem(at: destination.itemArray.firstIndex { $0.representedObject as? String == draftDestination } ?? -1)
        visible.forEach { $0.removeFromSuperview() }; visible = []
        for option in options {
            let button = NSButton(checkboxWithTitle: option.title + (option.writable ? "" : " · solo lectura"), target: nil, action: nil)
            button.state = draftIDs.contains(option.id) ? .on : .off
            visible.append(button); list.addSubview(button)
        }
        updateStatus(); needsLayout = true
    }
    func requestAccess() {
        guard let screen, !requesting else { return }
        captureDraft(); message = ""; requesting = true; updateStatus()
        screen.controller.requestPermission { [weak self] _ in
            self?.requesting = false; self?.reloadOptions()
        }
    }
    func save() {
        guard let screen else { return }; captureDraft()
        do {
            try screen.controller.saveSettings(enabled: enabled.state == .on, destination: draftDestination, visibleIDs: Array(draftIDs))
            screen.refresh(); dismiss()
        } catch { message = error.localizedDescription; updateStatus() }
    }
    func dismiss() { if let onDismiss { onDismiss() } else { removeFromSuperview(); screen?.window?.makeFirstResponder(screen) } }
    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss() }
        else if event.keyCode == 36 && event.modifierFlags.contains(.command) { save() }
        else { super.keyDown(with: event) }
    }
}
