import AppKit

public final class HistoryScreen: NSView {
    let reading: any HistoryReading
    let commands: any HistoryCommands
    let progress: HistoryProgress
    let exportDestination: (any HistoryExportDestination)?
    let changed: () -> Void
    let notice: (String, (() -> Void)?, HistoryNoticeKind) -> Void
    let transparent: Bool
    let calendarOptions: (() -> NSView)?
    let scroll = NSScrollView()
    let content = HistoryCanvas()
    var dark: Bool
    var message = ""
    var receipt: HistoryReceipt?
    var limit = 20
    var optionsOpen = false
    var othersOpen = false
    var detailIDs = Set<String>()
    var editor: HistoryEditor?
    var selectedDay: Int?
    var chart: HistoryChart?
    public override var isFlipped: Bool { true }
    public init(reading: any HistoryReading, commands: any HistoryCommands, progress: HistoryProgress,
                dark: Bool = false, exportDestination: (any HistoryExportDestination)? = nil,
                calendarOptions: (() -> NSView)? = nil, transparent: Bool = false,
                notice: @escaping (String, (() -> Void)?, HistoryNoticeKind) -> Void = { _, _, _ in }, changed: @escaping () -> Void = {}) {
        self.reading = reading; self.commands = commands; self.progress = progress; self.dark = dark
        self.exportDestination = exportDestination; self.calendarOptions = calendarOptions; self.changed = changed
        self.notice = notice; self.transparent = transparent
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 520))
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.documentView = content
        scroll.autohidesScrollers = true; addSubview(scroll)
        setAccessibilityLabel("Historial")
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    /// Out of sight it only keeps the theme: the shell refreshes a screen when it shows it.
    public func setDark(_ value: Bool) { dark = value; if !isHiddenOrHasHiddenAncestor { refresh() } }
    public func refresh() {
        guard editor == nil else { return }
        let offset = scroll.contentView.bounds.origin
        let focused = (window?.firstResponder as? NSView)?.identifier
        content.subviews.filter { $0 !== chart && !($0 is HistoryRow) }.forEach { $0.removeFromSuperview() }
        do { rebuild(try progress.snapshot()) }
        catch {
            content.subviews.filter { $0 is HistoryRow }.forEach { $0.removeFromSuperview() }
            message = "No se ha podido leer el progreso. Inténtalo de nuevo."; buildError()
        }
        if let focused, let control = findControl(focused, in: content), window?.firstResponder !== control {
            window?.makeFirstResponder(control)
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset.y, max(0, content.frame.height - bounds.height))))
        needsDisplay = true
    }
    @discardableResult func perform(_ action: () throws -> Void) -> Bool {
        let focused = (window?.firstResponder as? NSView)?.identifier
        func restoreFocus() {
            if let focused, let control = findControl(focused, in: content) { window?.makeFirstResponder(control) }
        }
        do { try action(); message = ""; changed(); refresh(); restoreFocus(); return true }
        catch {
            message = "No se ha podido guardar. Mantén la app abierta."
            notice(message, nil, .error); refresh(); restoreFocus(); return false
        }
    }
    public override func layout() {
        super.layout()
        if scroll.frame.size != bounds.size {
            scroll.frame = bounds
            if let editor { editor.frame = NSRect(x: 32, y: 28, width: bounds.width - 64, height: 370) }
            else { refresh() }
        }
    }
    public override func draw(_ dirtyRect: NSRect) {
        if !transparent { HistoryBackdrop.draw(bounds, dark: dark) }
    }
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, editor != nil { closeEditor(); return }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z", receipt != nil {
            undo(); return
        }
        super.keyDown(with: event)
    }
}
