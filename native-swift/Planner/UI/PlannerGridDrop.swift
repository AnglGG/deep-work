import AppKit

/// A task dragged from the column: where it lands, its live preview and the drop.
extension PlannerGrid {
    func dragOver(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let id = PlannerPasteboard.taskID(from: sender.draggingPasteboard) else { clearDrop(); return [] }
        showDrop(at: convert(sender.draggingLocation, from: nil), taskID: id)
        return dropTime == nil ? [] : .copy
    }
    /// Where a task dropped at `point` goes, for the preview and the drop alike: into an own block under it, or a new
    /// block at the slot's time. A finished block's freed hours (after its session, `PlannerItem.freedFrom`) are free
    /// time: the drop there is a new block, starting no earlier than the session's end.
    static let composeDropID = "__composing__"
    func dropTarget(at point: NSPoint) -> (date: Date, block: String?)? {
        guard let slot = geometry.dropTime(at: point) else { return nil }
        if let comp = composing, let rect = composeRect(), rect.contains(point) { return (comp.start, Self.composeDropID) }
        let instant = geometry.instant(day: slot.day, y: point.y)
        let hit = placements.last { $0.item.kind == .block && $0.item.editable && $0.frame.contains(point) }
        if let hit, let freed = hit.item.freedFrom, instant >= freed { return (freeStart(day: slot.day, slot.date), nil) }
        return (slot.date, hit?.item.id)
    }
    func clearDrop() {
        guard dropTime != nil else { return }
        dropTime = nil; dropKey = nil; dropPreview = nil; redraw()
    }
    func showDrop(at point: NSPoint, taskID: String = "") {
        guard let target = dropTarget(at: point) else { clearDrop(); return }
        let date = target.date, block = target.block
        if let key = dropKey, key.id == taskID, key.date == date, key.block == block { return }
        dropKey = (taskID, date, block)
        dropTime = date
        dropPreview = previewDrop?(taskID, date, block)
        redraw()
    }
    @discardableResult func acceptDrop(_ pasteboard: NSPasteboard, at point: NSPoint) -> Bool {
        clearDrop()
        guard let id = PlannerPasteboard.taskID(from: pasteboard), let target = dropTarget(at: point) else { return false }
        if target.block == Self.composeDropID {
            onDropTaskInCompose?(id); return true
        }
        // On an own block the task joins it (several tasks in one block); elsewhere it gets a block of its own.
        if let block = target.block {
            onDropTaskInBlock(id, block); return true
        }
        onDropTask(id, target.date); return true
    }
}
