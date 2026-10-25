import AppKit
import CalendarDomain
import CalendarUI
import SessionUI
import NativeApp

/// Hosts Calendar's own preparation/agenda surfaces; owns only their disclosure state.
@MainActor final class DesktopSessionContext: NSView {
    let session: SessionScreen
    let runtime: NativeRuntime
    let agenda: CalendarAgendaView
    let preparation: CalendarPreparationView
    let toggle = NSButton(title: "Agenda · hoy y mañana", target: nil, action: nil)
    var expanded = false
    override var isFlipped: Bool { true }
    init(session: SessionScreen, runtime: NativeRuntime) {
        self.session = session; self.runtime = runtime
        let start: (PreparedCalendarStart) throws -> Void = { plan in
            try runtime.commands.startPrepared(runtime.calendar.preparedSession(plan.plannedEvent))
        }
        agenda = CalendarAgendaView(controller: runtime.calendar, onStart: start)
        preparation = CalendarPreparationView(controller: runtime.calendar,
            onDuration: { session.selectDuration(minutes: $0) }, onStart: start)
        super.init(frame: .zero)
        addSubview(session); addSubview(agenda); addSubview(preparation); addSubview(toggle)
        toggle.isBordered = false; toggle.font = .systemFont(ofSize: 11)
        toggle.target = self; toggle.action = #selector(showAgenda)
        agenda.isHidden = true; preparation.isHidden = true
        toggle.setAccessibilityLabel("Agenda de hoy y mañana")
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    @objc func showAgenda() { expanded.toggle(); refresh() }
    func refresh() {
        toggle.isHidden = !runtime.calendar.settings.enabled
        toggle.title = runtime.calendar.preparedEvent != nil ? "🎯 Bloque del calendario · ver preparación" : "Agenda · hoy y mañana"
        session.isHidden = expanded
        preparation.isHidden = !expanded || runtime.calendar.preparedEvent == nil
        agenda.isHidden = !expanded
        agenda.render(); preparation.render(); needsLayout = true
    }
    func appearance(_ dark: Bool) {
        session.setAppearance(dark: dark)
        agenda.setDark(dark); preparation.setDark(dark)
        toggle.contentTintColor = dark ? .lightGray : .darkGray
    }
    override func layout() {
        super.layout(); session.frame = bounds
        let compact = bounds.height < 580
        toggle.frame = NSRect(x: bounds.midX-170, y: bounds.height-(compact ? 95:105), width:340, height:24)
        let height: CGFloat = preparation.isHidden ? 0:150
        let top: CGFloat = compact ? 42:58
        preparation.frame = NSRect(x:bounds.midX-170,y:top,width:340,height:150)
        agenda.frame = NSRect(x:bounds.midX-170,y:top+height,width:340,height:bounds.height-top-height-110)
    }
    override func cancelOperation(_ sender: Any?) {
        expanded = false; refresh(); window?.makeFirstResponder(toggle)
    }
}
