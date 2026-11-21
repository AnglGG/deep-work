import AppKit

/// Ajustes › Calendarios: whether sessions are written to a calendar, which writable calendar receives them and which
/// calendars are shown, grouped by account. Nothing is stored until «Guardar»; the draft survives «Actualizar».
/// At 560 px or more it lays out in two columns (the organizer's Ajustes tab); narrower it keeps one column.
final class CalendarChooser: NSView {
    weak var screen: CalendarScreen?
    let enabled = NSButton(checkboxWithTitle: "Guardar sesiones en Calendario", target: nil, action: nil)
    let destination = NSPopUpButton(), status = NSTextField(wrappingLabelWithString: "")
    /// The composition's note under the status (Google receives only what you create or confirm); nil: none.
    let note: NSTextField?
    /// How far the note pushed «Destino de escritura» and the list down in one column (set by `layout`).
    var shift: CGFloat = 0
    /// The visible calendars' rows height in the wide layout (its card hugs them).
    var listRows: CGFloat?
    let scroll = NSScrollView(), list = ChooserList()
    /// One checkbox per entry of `options`, in the same order (grouped by account).
    var visible: [NSButton] = [], options: [CalendarOption] = []
    /// One heading per account, with the index of its first calendar in `options`.
    var groups: [(source: String, start: Int, label: NSTextField)] = []
    var buttons: [CalendarButton] = []
    var draftIDs: Set<String>, draftDestination: String
    var message = "", requesting = false
    /// `message` comes from reading the calendars (not from saving).
    private var loadFailed = false
    let onDismiss: (() -> Void)?
    /// While open, the list is read again a few times: Google's calendar list arrives in the background.
    private var followUp: Timer?
    private var followUps = 0
    override var isFlipped: Bool { true }
    var wide: Bool { bounds.width >= 560 }
    init(screen: CalendarScreen, note: String? = nil, onDismiss: (() -> Void)? = nil) {
        self.screen = screen; self.onDismiss = onDismiss
        self.note = note.map { NSTextField(wrappingLabelWithString: $0) }
        draftIDs = Set(screen.controller.settings.visibleIDs); draftDestination = screen.controller.settings.destination
        super.init(frame: .zero)
        enabled.state = screen.controller.settings.enabled ? .on : .off
        enabled.setAccessibilityLabel("Guardar sesiones en Calendario")
        destination.setAccessibilityLabel("Destino de escritura")
        destination.target = self; destination.action = #selector(destinationChanged)
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        list.setAccessibilityLabel("Calendarios visibles")
        for view in [enabled, destination, status, scroll] { addSubview(view) }
        if let note = self.note { note.font = .systemFont(ofSize: 11); note.setAccessibilityLabel(note.stringValue); addSubview(note) }
        let save = CalendarButton("Guardar") { [weak self] in self?.save() }
        let allow = CalendarButton("Solicitar acceso") { [weak self] in self?.requestAccess() }
        let close = CalendarButton("Cancelar") { [weak self] in self?.dismiss() }
        save.emphasized = true
        buttons = [save, allow, close]
        for button in buttons { button.style = screen.style; addSubview(button) }
        reloadOptions()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { followUp?.invalidate() }
    func captureDraft() {
        for (option, button) in zip(options, visible) {
            if button.state == .on { draftIDs.insert(option.id) } else { draftIDs.remove(option.id) }
        }
        if let id = destination.selectedItem?.representedObject as? String { draftDestination = id }
    }
    /// Accounts in the order they first appear (Google's own first), calendars in their own order inside each.
    static func grouped(_ options: [CalendarOption]) -> [CalendarOption] {
        var order: [String] = []
        for option in options where !order.contains(option.source) { order.append(option.source) }
        return order.flatMap { source in options.filter { $0.source == source } }
    }
    func reloadOptions() {
        guard let screen else { return }
        do {
            options = Self.grouped(try screen.controller.settingsCalendars())
            // A read that works clears its own earlier failure («Cargando…»), never a failed save.
            if loadFailed { message = ""; loadFailed = false }
        } catch { options = []; message = error.localizedDescription; loadFailed = true }
        destination.removeAllItems()
        for option in options.filter(\.writable) {
            let name = Self.account(option.source)
            let account = option.source.isEmpty || name == option.title ? "" : " — " + name
            destination.addItem(withTitle: option.title + account); destination.lastItem?.representedObject = option.id
        }
        destination.selectItem(at: destination.itemArray.firstIndex { $0.representedObject as? String == draftDestination } ?? -1)
        visible.forEach { $0.removeFromSuperview() }; visible = []
        groups.forEach { $0.label.removeFromSuperview() }; groups = []
        for (index, option) in options.enumerated() {
            if groups.last?.source != option.source {
                let label = NSTextField(labelWithString: Self.account(option.source).uppercased())
                label.font = .systemFont(ofSize: 10, weight: .semibold); label.lineBreakMode = .byTruncatingTail
                label.setAccessibilityRole(.staticText)
                groups.append((option.source, index, label)); list.addSubview(label)
            }
            let button = NSButton(checkboxWithTitle: option.title, target: self, action: #selector(visibilityChanged))
            button.state = draftIDs.contains(option.id) ? .on : .off
            button.lineBreakMode = .byTruncatingTail
            button.setAccessibilityLabel(option.title + (option.writable ? "" : ", solo lectura") + ", " + Self.account(option.source))
            visible.append(button); list.addSubview(button)
        }
        updateStatus(); needsLayout = true
    }
    /// «Google · ana@x.com» → «ana@x.com»; EventKit sources keep their name; no source reads «Este Mac».
    static func account(_ source: String) -> String {
        if source.isEmpty { return "Este Mac" }
        return source.hasPrefix("Google · ") ? String(source.dropFirst("Google · ".count)) : source
    }
    @objc func visibilityChanged() { captureDraft(); needsDisplay = true }
    @objc func destinationChanged() { captureDraft(); styleRows() }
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
        } catch { message = error.localizedDescription; loadFailed = false; updateStatus() }
    }
    func dismiss() { if let onDismiss { onDismiss() } else { removeFromSuperview(); screen?.window?.makeFirstResponder(screen) } }
    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss() }
        else if event.keyCode == 36 && event.modifierFlags.contains(.command) { save() }
        else { super.keyDown(with: event) }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        followUp?.invalidate(); followUp = nil
        guard window != nil else { return }
        followUps = 0
        followUp = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.window != nil, self.followUps < 6 else { timer.invalidate(); return }
                self.followUps += 1; self.reloadIfChanged()
            }
        }
    }
    /// Reads the list again and rebuilds it only when calendars appeared, left or changed (the draft is kept).
    func reloadIfChanged() {
        guard let screen, !requesting, let fresh = try? screen.controller.settingsCalendars(),
              Self.grouped(fresh) != options else { return }
        captureDraft(); reloadOptions()
    }
}

final class ChooserList: NSView { override var isFlipped: Bool { true } }
