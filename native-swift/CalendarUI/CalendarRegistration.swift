import AppKit

extension CalendarScreen {
    public func reportError(_ error: Error) { feedback = error.localizedDescription; render() }
    func registerWork() {
        let end = presentationNow(), start = end.addingTimeInterval(-1800)
        let draft = CalendarEvent(calendarID: controller.settings.destination, title: "",
            start: CalendarDates.text(start), end: CalendarDates.text(end))
        openEditor(nil, draft: draft, manual: true)
    }
}
