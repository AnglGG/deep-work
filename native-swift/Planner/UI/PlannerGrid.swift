import AppKit

/// The hours of the visible days with their boxes. This file: what the grid holds, how it lays its boxes out, hover and
/// selection. Its gestures, keys, drops, drafts, pushes, free gaps and drawing are the `PlannerGrid*.swift` extensions.
final class PlannerGrid: NSView, NSViewToolTipOwner, PointerCursor {
    enum Gesture {
        case create(day: Int, from: Date, to: Date)
        case move(id: String, grab: TimeInterval, start: Date, end: Date)
        /// `top`: the start moves (the block grows or shrinks upwards); otherwise the end does.
        case resize(id: String, start: Date, end: Date, top: Bool)
        /// Dragging the bottom edge of the live composing block draft.
        case resizeCompose(start: Date, end: Date, limit: Date)
        /// Whether it changes a block (not a new one being drawn).
        var changesBlock: Bool { switch self { case .create, .resizeCompose: return false; case .move, .resize: return true } }
        var id: String? { switch self { case .create, .resizeCompose: nil; case let .move(id, _, _, _), let .resize(id, _, _, _): id } }
    }
    var state: PlannerState
    let palette = PlannerPalette()
    private(set) var geometry: PlannerGeometry
    /// Points per hour: the calendar sets it so 8:00–24:00 fills its height.
    var hourHeight: CGFloat = 60 { didSet { if hourHeight != oldValue { relayout() } } }
    private(set) var placements: [PlannerPlacement] = []
    private(set) var itemViews: [String: PlannerItemView] = [:]
    var onCorrectTime: (String, PlannerStretch, Date, Date?) -> Void = { _, _, _, _ in }
    var correction: (id: String, part: PlannerStretch, top: Bool, origin: NSPoint)?
    let correctionLabel = NSTextField(labelWithString: "")
    var gesture: Gesture?
    /// What the drag under way does to the day (`PlannerGridPush`), drawn live.
    var rearrangement: PlannerRearrangement?
    /// The press turned into a drag (`moved`), whose first step was told (`began`).
    var moved = false, began = false
    /// The item under a press that did not move: a click opens it.
    var pressedID: String?
    /// ⌥ held when the move began: dropping leaves a copy.
    var copying = false
    /// Where the moved block was, drawn as a dashed ghost while it moves.
    var ghost: (frame: NSRect, title: String)?
    /// ⇧ held at the press or during the drag of a new block (or at a double click) allows overlapping what is there.
    var createAllowsOverlap = false
    /// The press only put away an open card or a selection.
    var dismissed = false
    private(set) var hoveredID: String?
    /// The block or event last clicked (BloqueGestos): shortcuts and the context menu act on it.
    private(set) var selectedID: String?
    /// The block that shows its resize grip (see `PlannerItemView.grip`).
    private(set) var gripID: String?
    /// The pointer's last time slot, where ⌘V pastes.
    var pointerTime: Date?

    // Drop of a task from the column.
    var previewDrop: ((String, Date, String?) -> PlannerDropPreview?)?
    var dropTime: Date?, dropPreview: PlannerDropPreview?
    var dropKey: (id: String, date: Date, block: String?)?

    // Drafts typed in place.
    /// The new block waiting for its title (BloqueGestos 3).
    var draft: (start: Date, end: Date)?
    /// The draft notes work already done instead of planning a block.
    var draftNotes = false
    /// The own block the draft adds a task to (nil for a new block).
    var draftBlock: String?
    let draftField = NSTextField(), draftHint = PlannerDraftHint()

    // Free time.
    /// Free time can be planned: the gaps answer the pointer.
    var offersGaps = false { didSet { if offersGaps != oldValue { redraw() } } }
    var hoveredGap: DateInterval?
    /// «¿Qué haces a las 13:00?»: the slot waiting for a task from the column.
    var picking: DateInterval? { didSet { if picking != oldValue { redraw() } } }
    /// Live multi-task block draft being composed alongside the column.
    var composing: PlannerComposition? {
        didSet {
            if composing != oldValue {
                if composing != nil {
                    hoveredGap = nil
                    if draft != nil { endDraft() }
                }
                layoutDraft(); redraw()
            }
        }
    }

    var onStart: (String) -> Void = { _ in }, onFinish: (String) -> Void = { _ in }, onResume: (String) -> Void = { _ in }
    var onExtend: (String) -> Void = { _ in }, onPause: (String) -> Void = { _ in }, onDidIt: (String) -> Void = { _ in }
    var onJoin: (String) -> Void = { _ in }, onMoveLater: (String, Date) -> Void = { _, _ in }
    /// The block on its way to the hour its «Mover a 17:00» said: it glides there.
    private var gliding: String?
    func moveLater(_ id: String, _ to: Date) { gliding = id; vacated = true; onMoveLater(id, to); gliding = nil }
    /// A block just left from under the pointer: the second click of a double one is not for the hour it left free.
    var vacated = false
    var onReadjust: (String) -> Void = { _ in }, onPart: (String, String, Bool) -> Void = { _, _, _ in }
    /// The first step of a drag: the caller folds what an earlier gesture left (its toast).
    var onGestureBegan: () -> Void = {}
    /// `c` with focus on the calendar: opens an inline block draft on the next free slot.
    var onQuickCreate: () -> Void = {}
    var onCreateBlock: (Date, Date, String, Bool) -> Void = { _, _, _, _ in }
    /// A block moved or resized alone, and one that pushed others (or some out of the day).
    var onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }, onRearrange: (PlannerRearrangement) -> Void = { _ in }
    var onDropTask: (String, Date) -> Void = { _, _ in }
    /// A task dropped on an own block (task id, block id) and one typed into it (block id, title, minutes).
    var onDropTaskInBlock: (String, String) -> Void = { _, _ in }, onCreateTaskInBlock: (String, String, Int) -> Void = { _, _, _ in }
    var onLog: (Date, Date, String) -> Void = { _, _, _ in }
    var onGap: (DateInterval) -> Void = { _ in }
    var onGapAt: ((DateInterval, Date) -> Void)?
    var onComposeSpan: (Date, Date) -> Void = { _, _ in }
    var usesComposeSpan: () -> Bool = { false }
    var onComposeTitle: (String) -> Void = { _ in }
    var onComposeResize: (Date) -> Void = { _ in }
    var onComposeStep: (Int, Bool) -> Void = { _, _ in }
    var onComposeCommit: () -> Void = {}
    var onComposeMore: () -> Void = {}
    var onComposeCancel: () -> Void = {}
    /// Called when another inline draft («Apuntar trabajo aquí…») interrupts an active composition, preserving any typed draft.
    var onComposeInterrupt: (() -> Void)?
    var onDropTaskInCompose: ((String) -> Void)?
    var taskTransfer: (String) -> (title: String, run: () -> Void)? = { _ in nil }
    var onOpen: (String) -> Void = { _ in }, onEdit: (String) -> Void = { _ in }, onDuplicate: (String) -> Void = { _ in }
    var onCopy: (String) -> Void = { _ in }, onPaste: (Date) -> Void = { _ in }, onDelete: (String) -> Void = { _ in }
    var onColor: (String, String) -> Void = { _, _ in }, onCopyMove: (String, Date, Date) -> Void = { _, _, _ in }
    var onDeselect: () -> Void = {}
    /// Whether ⌘V has a block to paste (the caller's clipboard).
    var canPaste: () -> Bool = { false }
    /// Whether an own item's event fields can change (its card's `editable`): a worked block keeps its list, ↻ and ■,
    /// but its menu offers no Editar, Duplicar, Color or Eliminar.
    var fieldsEditable: (String) -> Bool = { _ in true }
    /// ↵ or VoiceOver's press on a block: opens its card with the keyboard focus inside it (a click opens it too, but
    /// leaves the focus on the calendar).
    var onOpenFocused: (String) -> Void = { _ in }
    /// A block's card is open over the calendar: ⌫ does not delete the selected block then.
    var detailOpen: () -> Bool = { false }
    /// What is painted under the boxes and over them.
    let ground = PlannerMarks(), overlay = PlannerMarks()
    override var isFlipped: Bool { true }

    init(state: PlannerState) {
        self.state = state; geometry = PlannerGeometry(state: state, width: 0)
        super.init(frame: .zero)
        addSubview(ground); addSubview(overlay)
        setUpDraft(); focusRingType = .none
        // ⌘Q with a title half written is a click somewhere else.
        NotificationCenter.default.addObserver(self, selector: #selector(leaving), name: NSApplication.willTerminateNotification, object: nil)
        registerForDraggedTypes([PlannerPasteboard.task])
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func leaving() { commitDraft(more: false) }

    // MARK: layout

    func update(_ state: PlannerState) {
        dropKey = nil
        let before = self.state
        self.state = state; gesture = nil; ghost = nil; rearrangement = nil
        if let id = selectedID, !state.items.contains(where: { $0.id == id }) { selectedID = nil }
        relayout()
        // A block that just became worked time flashes: its session ended, or «Lo hice».
        let open = Dictionary(before.items.filter { $0.kind == .block && ($0.active || $0.session == nil) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for item in state.items where item.kind == .block && !item.active && item.session != nil && open[item.id] != nil { itemViews[item.id]?.flash() }
    }
    /// The items as the drag under way leaves them.
    private var shownItems: [PlannerItem] {
        guard let id = gesture?.id, !copying || gesture?.changesBlock == true else { return state.items }
        var moves: [String: (Date, Date)] = [:]
        if let rearrangement { for move in [rearrangement.block] + rearrangement.pushed { moves[move.id] = (move.start, move.end) } }
        else if case let .move(_, _, start, end)? = gesture { moves[id] = (start, end) }
        else if case let .resize(_, start, end, _)? = gesture { moves[id] = (start, end) }
        return state.items.map { item in
            guard let (start, end) = moves[item.id] else { return item }
            var item = item; item.start = start; item.end = end; item.clash = false; return item
        }
    }
    func relayout() {
        geometry = PlannerGeometry(state: state, width: bounds.width, hourHeight: hourHeight)
        let previous = placements
        placements = geometry.placements(shownItems)
        let pushed = Set(rearrangement?.pushed.map(\.id) ?? []), stuck = Set(rearrangement?.overflow ?? [])
        var added = false
        // Once, not for each box: it goes through all of them.
        let next = nextID
        var reused: [String: PlannerItemView] = [:]
        for placement in placements {
            let id = placement.item.id, view: PlannerItemView
            if let existing = itemViews[id], existing.item.kind == placement.item.kind {
                if existing.placement != placement || !sameMinute(existing.now, state.now) || existing.calendar != state.calendar {
                    let from = existing.frame
                    existing.now = state.now; existing.calendar = state.calendar; existing.placement = placement
                    // Pushed blocks glide out of the way; the one under the pointer follows it.
                    if gesture?.changesBlock == true && id != gesture?.id || id == gliding, from != existing.frame { Motion.move(existing, from: from) }
                }
                view = existing
            } else {
                view = makeView(placement); added = true
            }
            view.hovered = id == hoveredID; view.selected = id == selectedID; view.next = id == next; view.grip = id == gripID
            view.stuck = stuck.contains(id); view.changing = pushed.contains(id) || (began && gesture?.id == id)
            reused[id] = view
        }
        for (id, view) in itemViews where reused[id] !== view { view.removeFromSuperview() }
        // Placement order is drawing order: sessions under the boxes, later lanes on top; all under the overlay.
        if added || placements.map(\.item.id) != previous.map(\.item.id) {
            for placement in placements { addSubview(reused[placement.item.id]!, positioned: .below, relativeTo: overlay) }
        }
        itemViews = reused
        layoutDraft()
        if gesture == nil {
            removeAllToolTips()
            for placement in placements { addToolTip(placement.frame, owner: self, userData: nil) }
            if let hoveredGap, !gaps.contains(hoveredGap) { self.hoveredGap = nil }
            nameGaps()
        }
        redraw()
    }
    /// The day tells minutes: a second more changes no box (the running countdown has its own `tick`).
    private func sameMinute(_ a: Date, _ b: Date) -> Bool { (a.timeIntervalSince1970 / 60).rounded(.down) == (b.timeIntervalSince1970 / 60).rounded(.down) }
    private func makeView(_ placement: PlannerPlacement) -> PlannerItemView {
        let view = PlannerItemView(placement, palette: palette, now: state.now, calendar: state.calendar), id = placement.item.id
        view.onStart = { [weak self] in self?.onStart($0) }; view.onFinish = { [weak self] in self?.onFinish($0) }
        view.onResume = { [weak self] in self?.onResume($0) }; view.onExtend = { [weak self] in self?.onExtend($0) }
        view.onPause = { [weak self] in self?.onPause($0) }; view.onDidIt = { [weak self] in self?.onDidIt($0) }
        view.onReadjust = { [weak self] in self?.onReadjust($0) }; view.onJoin = { [weak self] in self?.onJoin($0) }
        view.onMoveLater = { [weak self] in self?.moveLater($0, $1) }
        view.onPart = { [weak self] part, done in self?.onPart(id, part, done) }
        view.onOpen = { [weak self] id in self?.select(id); self?.onOpenFocused(id) }
        return view
    }
    func redraw() { layoutMarks() }
    // The ground is the layer's colour: no bitmap the size of the day is kept for it.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.cgColor(palette.background, for: effectiveAppearance) }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size; super.setFrameSize(newSize); if changed { relayout() }
    }
    /// One second went by: only the running block's countdown changes.
    func tick(_ now: Date) { for view in itemViews.values where view.look == .running { view.tick(now) } }
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        placement(at: point).flatMap { itemViews[$0.item.id]?.toolTip } ?? ""
    }
    func placement(at point: NSPoint) -> PlannerPlacement? { placements.last { $0.frame.contains(point) } }

    // MARK: hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    func hover(at point: NSPoint?) {
        hover(id: point.flatMap { placement(at: $0) }.flatMap { $0.item.kind == .block ? $0.item.id : nil })
        let gap = point.flatMap(gap(at:))
        if gap != hoveredGap { hoveredGap = gap; redraw() }
    }
    func hover(id: String?) {
        guard id != hoveredID else { return }
        hoveredID = id; for (key, view) in itemViews { view.hovered = key == id }
    }
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hover(at: point); pointerTime = geometry.time(at: point)?.date
        (pointerCursor(at: point) ?? .arrow).set()
    }
    override func mouseExited(with event: NSEvent) { hover(at: nil); Pointer.update(event) }
    /// The edges of an own block (or the bottom edge of a composing draft) resize. The rest keeps the arrow.
    func pointerCursor(at point: NSPoint) -> NSCursor? {
        timeEdge(point) != nil || edge(at: point) != nil || onComposeBottomEdge(at: point) ? .resizeUpDown : nil
    }

    // MARK: selection

    override var acceptsFirstResponder: Bool { true }
    /// With the keyboard on the calendar, the system's ring hugs the selected box (or the visible grid with none). It has
    /// the window's first focus and takes it back from its cards: only ⇥ and ↑ ↓ show the ring, never a click or an opening.
    var showsFocus = false { didSet { if showsFocus != oldValue { focusRingType = showsFocus ? .exterior : .none; noteFocusRingMaskChanged() } } }
    override func becomeFirstResponder() -> Bool { showsFocus = KeyboardFocus.tabbing; if showsFocus, selectedID == nil { arrive() }; return true }
    /// The block that was selected when the keyboard left: ⇥ comes back to it.
    private var place: String?
    /// The white border says where the keyboard is: it goes with it.
    func leave() { if selectedID != nil { place = selectedID; select(nil) } }
    func forgetPlace() { place = nil; select(nil) }
    /// ⇥ always lands on something that can be seen: that block, or what comes next.
    func arrive() {
        guard let id = place.flatMap({ itemViews[$0] == nil ? nil : $0 }) ?? upcoming?.id else { return }
        select(id, grip: false)
        guard let view = itemViews[id] else { return }
        scrollToVisible(view.frame.insetBy(dx: 0, dy: -24))
        // Once the window has moved the keyboard, or VoiceOver would only say «Calendario».
        DispatchQueue.main.async { [weak view] in if let view, view.selected { NSAccessibility.post(element: view, notification: .focusedUIElementChanged) } }
    }
    override var focusRingMaskBounds: NSRect { selectedID.flatMap { itemViews[$0]?.frame } ?? visibleRect.insetBy(dx: 4, dy: 4) }
    override func drawFocusRingMask() { NSBezierPath(continuousRect: focusRingMaskBounds, radius: selectedID.flatMap { itemViews[$0]?.radius } ?? 14).fill() }
    func select(_ id: String?, grip: Bool = true) {
        showGrip(grip ? id : nil)
        guard id != selectedID else { return }
        selectedID = id; for (key, view) in itemViews { view.selected = key == id }
        noteFocusRingMaskChanged(); redraw()
    }
    func showGrip(_ id: String?) {
        guard id != gripID else { return }
        gripID = id; for (key, view) in itemViews { view.grip = key == id }
    }
    override func keyDown(with event: NSEvent) { if !handleKey(event) { super.keyDown(with: event) } }
    override func menu(for event: NSEvent) -> NSMenu? {
        if draft != nil { commitDraft(more: false) }
        let point = convert(event.locationInWindow, from: nil)
        pointerTime = geometry.time(at: point)?.date
        let item = placement(at: point)?.item, own = item.flatMap { $0.kind == .session ? nil : $0 }
        // The border goes with the keyboard, also with the other button.
        if own != nil { window?.makeFirstResponder(self) }
        select(own?.id)
        return contextMenu(for: own)
    }

    // NSView members an extension cannot override: they hand over to `PlannerGridGestures`, `…Drop` and `…Drawing`.
    override func mouseDown(with event: NSEvent) { stopEdge(); edgeFrom = event.locationInWindow.y; press(event) }
    override func mouseDragged(with event: NSEvent) { drag(event); followEdge(event) }
    /// The day is taller than its window: near its upper or lower edge the hours go on under what is being dragged, the faster the nearer.
    private var edgeTimer: Timer?
    /// Where the drag began, in the window. What is first in the day is taken right by the edge: from there, only going on towards it counts.
    private var edgeFrom: CGFloat?, edgeStep: TimeInterval = 0
    /// The button may come up where nobody says so: another app in front, the window closed.
    var pressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    private static let edgeZone: CGFloat = 36
    /// How far into the zone of the upper edge (negative) or the lower one: 0 between the two.
    private func edge(_ y: CGFloat, of clip: NSClipView) -> CGFloat {
        y < clip.bounds.minY + Self.edgeZone ? y - clip.bounds.minY - Self.edgeZone : max(0, y - clip.bounds.maxY + Self.edgeZone)
    }
    @discardableResult func scrollEdge(at window: NSPoint) -> Bool {
        guard let clip = enclosingScrollView?.contentView, frame.height > clip.bounds.height + 1 else { return false }
        let into = edge(clip.convert(window, from: nil).y, of: clip)
        let to = max(0, min(frame.height - clip.bounds.height, clip.bounds.minY + max(-14, min(14, into / 3))))
        guard abs(to - clip.bounds.minY) >= 0.5 else { return false }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: to)); enclosingScrollView?.reflectScrolledClipView(clip); return true
    }
    private func followEdge(_ event: NSEvent) {
        edgeTimer?.invalidate(); edgeTimer = nil
        guard began, gesture != nil else { return }
        if let from = edgeFrom, let clip = enclosingScrollView?.contentView {
            let start = edge(clip.convert(NSPoint(x: 0, y: from), from: nil).y, of: clip), now = edge(clip.convert(event.locationInWindow, from: nil).y, of: clip)
            if now * start <= 0 { edgeFrom = nil } else if abs(now) < abs(start) + 12 { return }
        }
        // One step a frame, however many times the pointer moves in it.
        let time = ProcessInfo.processInfo.systemUptime
        if time - edgeStep >= 1 / 70 { edgeStep = time; guard scrollEdge(at: event.locationInWindow) else { return } }
        // The pointer may stay there: the same place is another hour.
        let timer = Timer(timeInterval: 1 / 60, repeats: false) { [weak self] _ in MainActor.assumeIsolated { if let self, self.pressed() { self.mouseDragged(with: event) } } }
        RunLoop.main.add(timer, forMode: .common); edgeTimer = timer
    }
    private func stopEdge() { edgeTimer?.invalidate(); edgeTimer = nil }
    override func mouseUp(with event: NSEvent) { stopEdge(); release(event) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { scrollEdge(at: sender.draggingLocation); return dragOver(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { clearDrop() }
    override func draggingEnded(_ sender: NSDraggingInfo) { clearDrop() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptDrop(sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil))
    }
}
