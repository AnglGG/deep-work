import AppKit

extension ShellHostView {
    func releaseHiddenFocus(_ target: ShellDestination) {
        guard target != selected, let responder = window?.firstResponder else { return }
        let outgoing: NSView
        switch selected {
        case .session: outgoing = slots.session.view
        case .history: outgoing = slots.history.view
        case .calendar: outgoing = slots.calendar.view
        }
        let candidate = (responder as? NSTextView)?.delegate as? NSView ?? responder as? NSView
        if let candidate, candidate === outgoing || candidate.isDescendant(of: outgoing) {
            window?.makeFirstResponder(nil)
        }
    }
}
