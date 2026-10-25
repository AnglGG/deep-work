import AppKit
import CalendarDomain
import CalendarUI
import SessionUI
import NativeApp

/// Adapts Calendar presentation into Session's generic inline/scrolling surfaces.
/// No record, preparation or duration policy belongs to this view.
@MainActor final class DesktopSessionContext: NSView {
    let session: SessionScreen
    let runtime: NativeRuntime
    let agenda: CalendarAgendaView
    let preparation: CalendarPreparationView
    var contextHeight: CGFloat = 0
    private var focusedActiveID: String?
    override var isFlipped: Bool { true }
    init(session: SessionScreen, runtime: NativeRuntime) {
        self.session = session; self.runtime = runtime
        let start: (PreparedCalendarStart) throws -> Void = { plan in
            try runtime.commands.startPrepared(runtime.calendar.preparedSession(plan.plannedEvent))
        }
        agenda = CalendarAgendaView(controller: runtime.calendar, onStart: start)
        preparation = CalendarPreparationView(controller: runtime.calendar,
            onDuration: { [weak session] in runtime.calendar.detachDuration(); session?.selectDuration(minutes: $0) }, onStart: start)
        super.init(frame: .zero)
        preparation.useInlinePresentation()
        preparation.onPresentationChange = { [weak self] in self?.refresh() }
        session.onDurationChange = { runtime.calendar.detachDuration() }
        addSubview(session)
        agenda.setExpanded(false)
        agenda.onDisclosureChange = { [weak self] in
            guard let self else { return }
            refresh(); layoutSubtreeIfNeeded()
            if agenda.isExpanded { session.revealContextFlow() }
        }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func showAgenda() {
        guard runtime.calendar.settings.enabled else { return }
        agenda.setExpanded(!agenda.isExpanded); agenda.focusSummary()
    }
    func refresh() {
        let enabled = runtime.calendar.settings.enabled
        if !enabled && agenda.isExpanded { agenda.setExpanded(false) }
        preparation.render(); agenda.render()
        if !runtime.calendar.isSessionActive { contextHeight = enabled ? preparation.inlineHeight : 0 }
        session.setPreparationContext(preparation, height: contextHeight, hidden: runtime.calendar.isSessionActive)
        session.setContextFlow(enabled ? agenda : nil, height: agenda.isExpanded ? 340 : 48)
        needsLayout = true
    }
    func synchronizeFocus() {
        let activeID = runtime.sessions.snapshot().active?.id
        defer { focusedActiveID = activeID }
        if activeID != nil && activeID != focusedActiveID && !session.isHiddenOrHasHiddenAncestor {
            session.focusPrimaryControl()
        }
    }
    func appearance(_ dark: Bool) {
        session.setAppearance(dark: dark); agenda.setDark(dark); preparation.setDark(dark)
    }
    override func layout() { super.layout(); session.frame = bounds; session.layoutSubtreeIfNeeded() }
    override func cancelOperation(_ sender: Any?) { agenda.cancelOperation(sender) }
}
