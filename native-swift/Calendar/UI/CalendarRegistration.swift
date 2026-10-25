import AppKit

extension CalendarScreen {
    public func reportError(_ error: Error) { feedback = error.localizedDescription; render() }
    func revealRegisteredWork(_ id: String) {
        guard let node = timeline.nodes.first(where: { $0.segment?.sessionID == id }) else { return }
        selectedSegment = node.segment; selected = node.event
        initialScrollPending = false
        scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,node.frame.minY-60)))
        scroll.reflectScrolledClipView(scroll.contentView)
        window?.makeFirstResponder(node)
    }
    func registerWork() {
        let end = presentationNow(), start = end.addingTimeInterval(-1800)
        let draft = CalendarEvent(calendarID: controller.settings.destination, title: "",
            start: CalendarDates.text(start), end: CalendarDates.text(end))
        openEditor(nil, draft: draft, manual: true)
    }
}
