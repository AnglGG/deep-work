import AppKit
import MotionSystem

/// Tareas' rows inside a scroll view, so no loaded task hides behind the room: while the rows fit it never scrolls; with
/// more rows than room (many open tasks, or an unfolded «Hechas») it scrolls as Bloque's checklist does (`NotchBlockList`):
/// a `fade`-tall band inside each end, opaque with a hairline over the edge with more rows past it (`NotchListFade`, so no
/// sliver of a row shows under the tabs), a row that takes keyboard focus brought wholly between the bands, and a rest on
/// a row's top after a trackpad or wheel scroll.
/// The document's x matches the list's (its bounds start `pad` left of 0, for the focused row's wash).
final class NotchTaskScroll: NSScrollView {
    let rows = NotchTaskRows()
    private let topFade = NotchListFade(top: true), bottomFade = NotchListFade(top: false)
    private var boundsToken: NSObjectProtocol?, scrollEndToken: NSObjectProtocol?
    /// The band kept at each end: `NotchBlockList.fade` while the rows scroll, 0 when they fit.
    private(set) var band: CGFloat = 0
    /// Offsets a scroll rests on: each row's top under the top band (set by the list).
    var restOffsets: () -> [CGFloat] = { [] }
    init() {
        super.init(frame: .zero)
        drawsBackground = false; borderType = .noBorder
        hasVerticalScroller = false; hasHorizontalScroller = false; autohidesScrollers = true
        scrollerStyle = .overlay; scrollerKnobStyle = .light
        horizontalScrollElasticity = .none; verticalScrollElasticity = .none
        contentView.drawsBackground = false; contentView.postsBoundsChangedNotifications = true
        documentView = rows
        addSubview(topFade); addSubview(bottomFade)
        boundsToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main) { [weak self] _ in
            self?.updateFades()
        }
        scrollEndToken = NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: self, queue: .main) { [weak self] _ in
            self?.restOnRow()
        }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    deinit { [boundsToken, scrollEndToken].compactMap { $0 }.forEach { NotificationCenter.default.removeObserver($0) } }
    /// The rows' height (bands included) and whether they scroll; rows that fit go back to the top.
    func update(contentHeight: CGFloat, band: CGFloat, pad: CGFloat) {
        self.band = band
        let scrolls = contentHeight > contentSize.height + 0.5
        if hasVerticalScroller != scrolls { hasVerticalScroller = scrolls }
        verticalScrollElasticity = scrolls ? .allowed : .none
        let size = NSSize(width: contentSize.width, height: max(contentHeight, contentSize.height))
        if rows.frame.size != size { rows.frame.size = size }
        if rows.bounds.origin != NSPoint(x: -pad, y: 0) { rows.setBoundsOrigin(NSPoint(x: -pad, y: 0)) }
        if !scrolls, offset != 0 { scroll(to: 0) } else if offset > maxOffset { scroll(to: maxOffset) }
        rows.needsDisplay = true; updateFades()
    }
    var offset: CGFloat { contentView.bounds.minY }
    var maxOffset: CGFloat { max(0, rows.frame.height - contentView.bounds.height) }
    func scroll(to y: CGFloat, animated: Bool = false) {
        let y = min(maxOffset, max(0, y))
        guard abs(offset - y) > 0.5 else { return }
        guard animated else { contentView.scroll(to: NSPoint(x: 0, y: y)); reflectScrolledClipView(contentView); updateFades(); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
        }, completionHandler: { [weak self] in
            guard let self else { return }
            reflectScrolledClipView(contentView); updateFades()
        })
    }
    /// Brings `rect` (the document's coordinates) wholly between the bands, resting on a row's top; a rect taller than the
    /// room shows its top.
    func reveal(_ rect: NSRect) {
        guard maxOffset > 0 else { return }
        let visible = contentView.bounds
        if rect.minY < visible.minY + band || rect.height > visible.height - 2 * band { scroll(to: rect.minY - band) }
        else if rect.maxY > visible.maxY - band {
            let needed = rect.maxY - visible.height + band
            scroll(to: restOffsets().filter { $0 >= needed - 0.5 }.min() ?? needed)
        }
    }
    /// After a trackpad or wheel scroll the rows settle on the nearest row's top (or the end).
    func restOnRow(animated: Bool = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        guard maxOffset > 0 else { return }
        let candidates = restOffsets().filter { $0 >= 0 && $0 <= maxOffset } + [0, maxOffset]
        guard let nearest = candidates.min(by: { abs($0 - offset) < abs($1 - offset) }) else { return }
        scroll(to: nearest, animated: animated)
    }
    /// Rows above or below the viewport.
    var scrollable: (up: Bool, down: Bool) {
        let visible = contentView.bounds
        return (visible.minY > 0.5, visible.maxY < rows.frame.height - 0.5)
    }
    override func tile() {
        super.tile()
        // NSScrollView reports itself flipped: its top edge is at minY then (placing the top band at maxY put it at the
        // bottom and left the real top edge bare, round 5).
        let top = isFlipped ? 0 : bounds.height - NotchBlockList.fade, bottom = isFlipped ? bounds.height - NotchBlockList.fade : 0
        topFade.frame = NSRect(x: 0, y: top, width: bounds.width, height: NotchBlockList.fade)
        bottomFade.frame = NSRect(x: 0, y: bottom, width: bounds.width, height: NotchBlockList.fade)
        updateFades()
    }
    private func updateFades() {
        let (up, down) = scrollable
        if topFade.isHidden == up { topFade.isHidden = !up }
        if bottomFade.isHidden == down { bottomFade.isHidden = !down }
    }
}

/// Tareas' rows: titles and details are drawn here by the list (`NotchTasksView.drawRows`); the circles, the «Hechas»
/// fold, the bin and the switch are subviews.
final class NotchTaskRows: NSView {
    var drawRows: () -> Void = {}
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { drawRows() }
}

/// «Hechas N»: folds and unfolds the done tasks; brought into view when it takes keyboard focus.
final class NotchFoldButton: SpokenButton {
    var revealed: (NSRect) -> Void = { _ in }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { revealed(frame) }
        return accepted
    }
}
