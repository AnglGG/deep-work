import AppKit

extension CalendarEditor {
    @objc func intervalChanged() {
        if manual && followsInterval {
            effective.stringValue = String(format:"%.2f",end.dateValue.timeIntervalSince(start.dateValue)/60)
        }
        screen?.layoutEditor(); needsLayout = true; needsDisplay = true
    }
    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSTextField === effective { followsInterval = false }
    }
}
