import AppKit

extension CalendarScreen {
    func selectEvent(_ event: CalendarEvent, segment: CalendarSegmentEntry? = nil) {
        guard editor == nil, startChoice == nil else { return }
        selected = event; selectedSegment = segment; render()
        if contextPanel.presented { window?.makeFirstResponder(contextPanel.close) }
    }
    func dismissContext(restoreFocus: Bool = true, animated: Bool = true) {
        let node = editorNode()
        selected = nil; selectedSegment = nil
        contextPanel.dismiss(animated: animated)
        contextPanel.start.isEnabled = false; contextPanel.edit.isEnabled = false
        timeline.nodes.forEach { $0.needsDisplay = true }
        if restoreFocus { window?.makeFirstResponder(node ?? self) }
    }
    func layoutContextPanel() {
        guard editor == nil, startChoice == nil, chooser == nil, daySummary == nil,
              let selected, let node = editorNode() else {
            contextPanel.dismiss(); return
        }
        let headerBusy = buttons["keep"]?.isHidden == false || !contextualMessage.isEmpty || controller.canUndo
        let minimumY = headerBusy ? scroll.frame.minY+8 : titleY
        let area = NSRect(x: scroll.frame.minX+8, y: minimumY,
                          width: scroll.frame.width-16, height: max(0, scroll.frame.maxY-minimumY-8))
        let visible = NSRect(x: scroll.frame.minX, y: sticky.frame.maxY, width: scroll.frame.width, height: max(0, scroll.frame.maxY-sticky.frame.maxY))
        let anchor = node.convert(node.bounds, to: self).intersection(visible)
        guard !anchor.isEmpty, area.width > 80, area.height > 100 else { contextPanel.dismiss(animated: false); return }
        let changed = contextPanel.reload(event: selected, segment: selectedSegment)
        let width = min(330, area.width), height = min(contextPanel.contentHeight(width: width), area.height)
        var x = min(max(area.minX, anchor.midX-width/2), area.maxX-width)
        var y = min(max(area.minY, anchor.maxY+10), area.maxY-height)
        if anchor.maxX+10+width <= area.maxX { x = anchor.maxX+10; y = min(max(area.minY, anchor.minY), area.maxY-height) }
        else if anchor.minX-10-width >= area.minX { x = anchor.minX-10-width; y = min(max(area.minY, anchor.minY), area.maxY-height) }
        else if anchor.maxY+10+height > area.maxY && anchor.minY-10-height >= area.minY { y = anchor.minY-10-height }
        contextPanel.present(at: NSRect(x: x, y: y, width: width, height: height), from: anchor, changed: changed)
    }
}
