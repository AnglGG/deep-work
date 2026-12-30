import AppKit

/// The detail card a click on a row opens beside the column.
extension TaskColumnView {
    /// The view the card lives in: the screen holding the column, so it can sit beside it over the planner.
    var detailHost: NSView {
        var view: NSView = self
        while view !== window?.contentView, let parent = view.superview { view = parent }
        return view
    }

    /// Opens (or refreshes in place) the detail card of task `id` beside its row.
    public func showDetail(_ id: String) {
        guard let row = rows[id] else { closeDetail(); return }
        let loaded = loadedNotes[id].flatMap { $0.version == row.item.version ? $0 : nil }
        if row.item.notes == nil, loaded == nil, let onLoadNotes, askedNotes.insert(id + "@" + row.item.version).inserted { onLoadNotes(id) }
        let card = TaskDetailCard(item: row.item, children: row.look.children, state: row.look.state, active: row.look.active, project: row.look.project,
                                  today: today, calendar: calendar, style: style, notes: loaded?.text, switching: row.look.switching, free: row.look.free)
        card.onTake = { [weak self, weak row] in self?.closeDetail(); row?.take() }
        card.onClose = { [weak self] in self?.closeDetail() }
        card.onEdit = { [weak self, weak row] in self?.closeDetail(); row?.beginEditing() }
        card.onStart = { [weak self, weak row] in self?.closeDetail(); row?.start() }
        card.onOpen = { [weak self] in self?.onOpen(id) }
        card.onDelete = { [weak self, weak row] in self?.closeDetail(); row?.perform(.delete) }
        card.onToggle = { [weak row] in row?.toggleComplete() }
        card.onToggleChild = { [weak self] child, done in done ? self?.onEdit(child, [.uncomplete]) : self?.onComplete(child) }
        detail?.removeFromSuperview(); detailPopover?.close(); detailPopover = nil
        detail = card; detailID = id
        // On screen, the system's popover (it closes itself with a click elsewhere or esc); in the checks' windows, laid over the host.
        let popover = SystemPopover(card, behavior: .transient) { [weak self] in
            self?.detailPopover = nil; self?.closeDetail()
            self?.detailClosedBy = Self.click.map { (id, $0) }
        }
        card.floats = false
        detailPopover = popover
        if popover.show(beside: row.bounds, of: row, edge: .maxX) { return }
        detailPopover = nil
        card.floats = true
        let host = detailHost
        host.addSubview(card)
        place(card, beside: row, in: host)
        if detailMonitor == nil {
            // A click anywhere else closes it and still does what it was for; a click on its own row toggles it there.
            detailMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let card = detail, event.window === card.window else { return event }
                let inCard = card.bounds.contains(card.convert(event.locationInWindow, from: nil))
                let inRow = detailID.flatMap { self.rows[$0] }.map { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
                if !inCard && !(inRow && event.type == .leftMouseDown) { closeDetail() }
                return event
            }
        }
    }
    /// Right of the column, level with the row (kept inside the host); over the column when the host has no room.
    func place(_ card: TaskDetailCard, beside row: TaskRowView, in host: NSView) {
        let rowRect = row.convert(row.bounds, to: host), column = convert(bounds, to: host)
        let hostHeight = host.bounds.height, height = card.frame.height
        // Tops measured from the host's top, whatever its flipping.
        let rowTop = host.isFlipped ? rowRect.minY : hostHeight - rowRect.maxY
        let anchor = rowTop + min(rowRect.height / 2, 28)
        let top = max(8, min(anchor - 40, hostHeight - height - 8))
        let roomRight = column.maxX + 10 + TaskDetailCard.width <= host.bounds.width - 8
        let x = roomRight ? column.maxX + 10 : max(8, column.maxX - TaskDetailCard.width - 8)
        card.frame = NSRect(x: x, y: host.isFlipped ? top : hostHeight - top - height, width: TaskDetailCard.width, height: height)
        card.arrowY = roomRight ? anchor - top : 0
    }
    /// While the list scrolls the card stays level with its row; once the row leaves the visible part of the list
    /// (under the header or past the bottom) the card closes instead of floating beside nothing.
    func followDetail() {
        guard let card = detail, let id = detailID, let row = rows[id], let host = card.superview else { return }
        let clip = scroll.contentView
        guard row.convert(row.bounds, to: clip).intersects(clip.bounds) else { closeDetail(); return }
        if let detailPopover { detailPopover.follow(row.bounds); return }
        place(card, beside: row, in: host)
    }
    /// The description read for task `id` at `version`; an open card on it grows to show it.
    public func setNotes(_ text: String?, for id: String, version: String) {
        loadedNotes[id] = (version, text)
        if detailID == id, rows[id]?.item.version == version, text != nil { showDetail(id) }
    }

    /// The click being handled: the same number when it goes down and when it comes up.
    static var click: Int? { NSApp.currentEvent.flatMap { [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0.eventNumber : nil } }
    /// The press that just closed this row's card (the popover closes itself): it does not open it again.
    func closedByThisClick(_ id: String) -> Bool { detailClosedBy.map { $0.id == id && $0.click == Self.click } ?? false }

    public func closeDetail() {
        detailPopover?.close(); detailPopover = nil
        detail?.removeFromSuperview(); detail = nil; detailID = nil
        if let detailMonitor { NSEvent.removeMonitor(detailMonitor) }; detailMonitor = nil
    }
}
