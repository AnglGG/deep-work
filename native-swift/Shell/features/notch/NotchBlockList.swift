import AppKit

/// Bloque's checklist: one 26 pt row per task, its circle (a `NotchCheck`, the button) and its title (drawn). It lives in a
/// scroll view so the unfolded list («y N más») stays inside the panel's cap: folded it shows at most
/// `ShellNotchFeed.blockTaskLimit` rows and never scrolls; unfolded it scrolls, a faint fade marks the edge with more rows
/// past it, and a circle that takes keyboard focus scrolls itself into view.
final class NotchBlockList: NSScrollView {
    let rows = NotchBlockRows()
    private let topFade = NotchListFade(top: true), bottomFade = NotchListFade(top: false)
    private var boundsToken: NSObjectProtocol?
    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false; borderType = .noBorder
        hasVerticalScroller = true; hasHorizontalScroller = false; autohidesScrollers = true
        scrollerStyle = .overlay; scrollerKnobStyle = .light
        horizontalScrollElasticity = .none; verticalScrollElasticity = .allowed
        contentView.drawsBackground = false; contentView.postsBoundsChangedNotifications = true
        documentView = rows
        addSubview(topFade); addSubview(bottomFade)
        boundsToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main) { [weak self] _ in
            self?.updateFades()
        }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    deinit { if let boundsToken { NotificationCenter.default.removeObserver(boundsToken) } }
    /// The rows' height and the viewport; a list that fits scrolls back to its top.
    func update(contentHeight: CGFloat) {
        let size = NSSize(width: contentSize.width, height: contentHeight)
        if rows.frame.size != size { rows.frame.size = size }
        if contentHeight <= contentSize.height + 0.5, contentView.bounds.origin.y != 0 { scrollToTop() }
        rows.needsDisplay = true; updateFades()
    }
    func scrollToTop() { contentView.scroll(to: .zero); reflectScrolledClipView(contentView); updateFades() }
    /// Rows above or below the viewport: a 10 pt fade to black on that edge.
    var scrollable: (up: Bool, down: Bool) {
        let visible = contentView.bounds
        return (visible.minY > 0.5, visible.maxY < rows.frame.height - 0.5)
    }
    override func tile() {
        super.tile()
        // The scroll view is not flipped: its top edge is at maxY.
        topFade.frame = NSRect(x: 0, y: bounds.height - 10, width: bounds.width, height: 10)
        bottomFade.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 10)
        updateFades()
    }
    private func updateFades() {
        let (up, down) = scrollable
        if topFade.isHidden == up { topFade.isHidden = !up }
        if bottomFade.isHidden == down { bottomFade.isHidden = !down }
    }
}

/// The checklist's rows: the titles are drawn here, the circles are subviews (`ShellNotchView.blockChecks`).
final class NotchBlockRows: NSView {
    struct Entry: Equatable { var task: ShellNotchTask; var focus: Bool }
    var entries: [Entry] = [] { didSet { if oldValue != entries { needsDisplay = true } } }
    /// Tasks the feed left out, counted on a last line «+N más en Deep Work» of the unfolded list (0: no line).
    var overflow = 0 { didSet { if oldValue != overflow { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    static let titleLeft: CGFloat = 30
    func titleRect(_ index: Int) -> NSRect {
        NSRect(x: Self.titleLeft, y: CGFloat(index) * ShellNotchView.blockTaskRow + 4, width: bounds.width - Self.titleLeft - 8, height: 18)
    }
    var overflowRect: NSRect { titleRect(entries.count) }
    override func draw(_ dirtyRect: NSRect) {
        // The task in focus semibold, a done one struck through.
        for (index, entry) in entries.enumerated() {
            NotchText.draw(entry.task.title, in: titleRect(index), size: 13, weight: entry.focus ? .semibold : .medium,
                           alpha: entry.task.done ? 0.5 : 1, color: Theme.white, strike: entry.task.done)
        }
        if overflow > 0 {
            NotchText.draw("+\(overflow) más en Deep Work", in: overflowRect.offsetBy(dx: 0, dy: 1), size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        }
    }
}

/// The fade on an edge of the scrolled checklist: black to clear, so a row cut by the edge reads as «more this way».
final class NotchListFade: NSView {
    let top: Bool
    init(top: Bool) { self.top = top; super.init(frame: .zero); isHidden = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        // Not flipped: angle 90 runs bottom to top.
        NSGradient(starting: .black.withAlphaComponent(top ? 0 : 0.9), ending: .black.withAlphaComponent(top ? 0.9 : 0))?.draw(in: bounds, angle: 90)
    }
}
