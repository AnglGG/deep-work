import AppKit
import QuartzCore

/// Press, drag and release: select and open, draw a new block, move and resize. What a move does to the rest of the day
/// is decided in `PlannerGridPush`.
extension PlannerGrid {
    /// The edge of an own block under the pointer: true for the top, false for the bottom. A short block keeps only
    /// its bottom edge, so it can still be grabbed to move.
    func edge(at point: NSPoint) -> Bool? {
        guard let hit = placement(at: point) ?? placement(at: NSPoint(x: point.x, y: point.y - 2)),
              hit.item.editable, hit.item.kind != .session else { return nil }
        // A finished block's freed hours are free time, and its worked part never resizes.
        if inFreedTime(hit, point) || worked(hit.item) { return nil }
        if point.y >= hit.frame.maxY - 6 && point.y <= hit.frame.maxY + 2 { return false }
        if hit.frame.height >= 24, point.y >= hit.frame.minY - 2 && point.y <= hit.frame.minY + 6 { return true }
        return nil
    }
    /// Whether `point` falls in `hit`'s freed hours (`PlannerItem.freedFrom`): after a finished block's session, where
    /// the planner treats the time as free for every gesture (press and drag, double click, drop).
    func inFreedTime(_ hit: PlannerPlacement, _ point: NSPoint) -> Bool {
        guard let freed = hit.item.freedFrom else { return false }
        return geometry.instant(day: hit.day, y: point.y) >= freed
    }
    /// A finished block (its session ended with ■): on its worked part a click or a double click opens its card and a
    /// drag does nothing (never moves or resizes what was worked); ↻ is the explicit way back into it.
    func worked(_ item: PlannerItem) -> Bool { item.kind == .block && item.finished && !item.active }

    func press(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = false; began = false; pressedID = nil; copying = false
        if event.clickCount > 1, vacated { gesture = nil; return }
        vacated = false
        if draft != nil { commitDraft(more: false) }
        if let comp = composing, onComposeBottomEdge(at: point) {
            gesture = .resizeCompose(start: comp.start, end: comp.end, limit: comp.limit)
            return
        }
        window?.makeFirstResponder(self); showsFocus = false
        guard let slot = geometry.time(at: point) else { return }
        pointerTime = slot.date
        // A finished block's freed hours are free time, resolved before anything else: a drag there draws a new block
        // (never moves or resizes the finished one) and a double click drafts one. A plain click still opens its card,
        // as on its worked part; ↻ (the start control) keeps its own press.
        let fromControl = superview.map { hitTest(convert(point, to: $0)) is PlannerStartButton } ?? false
        if let hit = placement(at: point), !fromControl, inFreedTime(hit, point) {
            if event.clickCount == 2 { gesture = nil; pressedID = nil; select(nil); onDeselect(); beginFreeDraft(day: slot.day, point: point, shift: event.modifierFlags.contains(.shift)); return }
            pressedID = hit.item.id
            createAllowsOverlap = event.modifierFlags.contains(.shift)
            let from = freeStart(day: slot.day, geometry.atNow(slot.date))
            gesture = .create(day: slot.day, from: from, to: from)
            return
        }
        if let hit = placement(at: point) {
            let item = hit.item
            // The worked part of a finished block: one or two clicks open its card (on mouse up), a drag does nothing.
            if worked(item) { gesture = nil; pressedID = item.id; return }
            // A double click inside an own block adds a task to it: never a new event over it.
            if event.clickCount == 2, let block = taskBlock(day: hit.day, at: slot.date), block.item.id == item.id {
                gesture = nil; select(nil); onDeselect()
                beginTaskDraft(block, at: geometry.snap(day: hit.day, y: point.y, rule: .down)); return
            }
            guard item.kind != .session else { gesture = nil; return }
            pressedID = item.id
            guard item.editable else { gesture = nil; return }
            // A press handed over by the start control always moves the block, wherever on the box it began.
            if !fromControl, let top = edge(at: point) { gesture = .resize(id: item.id, start: item.start, end: item.end, top: top) }
            else {
                gesture = .move(id: item.id, grab: geometry.snap(day: hit.day, y: point.y).timeIntervalSince(item.start), start: item.start, end: item.end)
                copying = event.modifierFlags.contains(.option)
                ghost = (hit.frame, item.title)
            }
            return
        }
        // The first click only puts away what is open; on free time with nothing open it asks what goes there (`release`).
        dismissed = selectedID != nil || detailOpen()
        select(nil); onDeselect()
        if event.clickCount == 2 {
            gesture = nil
            // Beside an own block, at its hours (its free margin), the new thing is a task in it too.
            if let block = taskBlock(day: slot.day, at: slot.date) { beginTaskDraft(block, at: geometry.snap(day: slot.day, y: point.y, rule: .down)); return }
            beginFreeDraft(day: slot.day, point: point, shift: event.modifierFlags.contains(.shift)); return
        }
        createAllowsOverlap = event.modifierFlags.contains(.shift)
        gesture = .create(day: slot.day, from: geometry.atNow(slot.date), to: slot.date)
    }
    /// A double click on free time (or a finished block's freed hours): an hour's draft from the clicked slot, cut at
    /// the next busy item (a block, a meeting; `freeSpan`) unless ⇧ is held; nothing shorter than a step.
    private func beginFreeDraft(day: Int, point: NSPoint, shift: Bool) {
        let start = freeStart(day: day, geometry.atNow(geometry.snap(day: day, y: point.y, rule: .down), floor: true))
        let end = min(geometry.dayEnd(day), start.addingTimeInterval(3600))
        let span = shift ? (start: start, end: end) : freeSpan(day: day, from: start, to: end)
        if span.end.timeIntervalSince(span.start) >= TimeInterval(PlannerGeometry.snapMinutes * 60) {
            if usesComposeSpan() { onComposeSpan(span.start, span.end) } else { beginDraft(span.start, span.end) }
        }
    }
    func drag(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil); moved = true
        if !began, let gesture {
            began = true; hoveredGap = nil; onGestureBegan()
            if let id = gesture.id { showGrip(id) }
            // A press on a finished block's freed hours that turns into a drag draws a new block: the block lets go.
            else if pressedID != nil { pressedID = nil; select(nil); onDeselect() }
            redraw()
        }
        switch gesture {
        case let .create(day, from, current)?:
            let to = geometry.snap(day: day, y: point.y)
            // ⇧ pressed at any point of the drag allows a deliberate overlap (it stays for the rest of this drag).
            let overlap = !createAllowsOverlap && event.modifierFlags.contains(.shift)
            if overlap { createAllowsOverlap = true }
            if to != current || overlap { gesture = .create(day: day, from: from, to: to); syncBlockDrafts(); redraw() }
        case let .move(id, grab, start, end)?:
            guard let slot = geometry.time(at: point) else { return }
            let duration = end.timeIntervalSince(start)
            var newStart = geometry.atNow(slot.date.addingTimeInterval(-grab))
            newStart = max(geometry.days[slot.day], min(newStart, geometry.dayEnd(slot.day).addingTimeInterval(-duration)))
            guard newStart != start else { return }
            gesture = .move(id: id, grab: grab, start: newStart, end: newStart.addingTimeInterval(duration))
            // Where it fits nowhere, the last place that did stays on screen.
            if !copying, let next = arrange(id, start: newStart, end: newStart.addingTimeInterval(duration), resizing: false) { rearrangement = next }
            relayout()
        case let .resize(id, start, end, top)?:
            guard let day = geometry.dayIndex(start) else { return }
            let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
            // The moving edge stays on the 15-min grid, at least one step from the other (which keeps its minutes).
            let base = geometry.days[day]
            func grid(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date {
                base.addingTimeInterval((date.timeIntervalSince(base) / step).rounded(rule) * step)
            }
            var (newStart, newEnd) = (start, end)
            if top { newStart = max(base, min(grid(end.addingTimeInterval(-step), .down), geometry.atNow(geometry.snap(day: day, y: point.y)))) }
            else { newEnd = min(geometry.dayEnd(day), max(grid(start.addingTimeInterval(step), .up), geometry.snap(day: day, y: point.y))) }
            guard newStart != start || newEnd != end else { return }
            gesture = .resize(id: id, start: newStart, end: newEnd, top: top)
            rearrangement = top ? nil : arrange(id, start: newStart, end: newEnd, resizing: true)
            relayout()
        case let .resizeCompose(start, end, limit)?:
            guard let day = geometry.dayIndex(start) else { return }
            let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
            let maxEnd = event.modifierFlags.contains(.shift) ? geometry.dayEnd(day) : limit
            let snapped = geometry.snap(day: day, y: point.y)
            let newEnd = min(maxEnd, max(start.addingTimeInterval(step), snapped))
            guard newEnd != end else { return }
            gesture = .resizeCompose(start: start, end: newEnd, limit: limit)
            layoutDraft(); redraw()
        case nil: break
        }
    }
    func release(_ event: NSEvent) {
        let finished = gesture, copy = copying, result = rearrangement, wasDismissing = dismissed
        gesture = nil; ghost = nil; copying = false; rearrangement = nil; dismissed = false
        defer { relayout() }
        if !moved, let id = pressedID {
            // A task's circle on the block completes it (or reopens it) without opening the card.
            if let view = itemViews[id], view.item.editable || view.item.active, let part = view.part(at: convert(event.locationInWindow, from: nil).applying(.init(translationX: -view.frame.minX, y: -view.frame.minY))) {
                onPart(id, part.id, part.done); return
            }
            select(id); onOpen(id); return
        }
        if !moved, case .create? = finished, !wasDismissing, event.clickCount == 1 {
            let pt = convert(event.locationInWindow, from: nil)
            if let gap = gap(at: pt), let slot = geometry.time(at: pt) {
                let clicked = geometry.instant(day: slot.day, y: pt.y)
                if let fn = onGapAt { fn(gap, clicked) } else { onGap(gap) }
                return
            }
        }
        guard moved, let finished else { return }
        switch finished {
        case let .create(day, from, to):
            let span = createSpan(day: day, from: from, to: to)
            guard span.end.timeIntervalSince(span.start) >= TimeInterval(PlannerGeometry.snapMinutes * 60) else { break }
            if let block = span.block { beginTaskDraft(block, span.start, span.end) }
            else if usesComposeSpan() { onComposeSpan(span.start, span.end) }
            else { beginDraft(span.start, span.end) }
        case let .resizeCompose(_, end, _):
            onComposeResize(end)
        case let .move(id, _, start, end), let .resize(id, start, end, _):
            // The pointer let go: the grip goes, whether or not the block changed (it stays selected when it did).
            showGrip(nil)
            let change = result ?? PlannerRearrangement(block: .init(id: id, start: start, end: end))
            guard let item = state.items.first(where: { $0.id == id }), item.start != change.block.start || item.end != change.block.end else { return }
            select(id, grip: false)
            if copy { onCopyMove(id, start, end) } else { commit(change) }
        }
    }
    /// esc while dragging puts the block back; otherwise it closes the draft, composition, or clears the selection.
    func cancel() {
        if gesture != nil { gesture = nil; ghost = nil; rearrangement = nil; moved = false; showGrip(nil); relayout(); return }
        if composing != nil { onComposeCancel(); return }
        if draft != nil { endDraft(); return }
        select(nil); onDeselect()
    }
}
