import AppKit
import CalendarDomain
import MotionSystem

/// Ajustes › Por resolver: the sessions whose hours and their event in Google do not agree, each with what it may do. One at a
/// time and only what he presses; the tab is there only when there is one.
final class CalendarConflictsView: NSView {
    private let read: () -> [CalendarSyncConflict]
    private let resolve: (CalendarSyncConflict, CalendarSyncConflict.Choice) throws -> Void
    private let calendar: Calendar
    var onCount: (Int) -> Void = { _ in }
    private(set) var conflicts: [CalendarSyncConflict] = []
    private(set) var rows: [Row] = []
    let intro = NSTextField(wrappingLabelWithString: ""), status = NSTextField(wrappingLabelWithString: "")
    private let scroll = NSScrollView(), list = Rows()
    /// The days of an old one may be still on their way from Google when it opens.
    private var followUp: Timer?, followUps = 0, chosen = false

    init(calendar: Calendar, read: @escaping () -> [CalendarSyncConflict],
         resolve: @escaping (CalendarSyncConflict, CalendarSyncConflict.Choice) throws -> Void) {
        self.calendar = calendar; self.read = read; self.resolve = resolve
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        for label in [intro, status] { label.font = .systemFont(ofSize: 12); label.textColor = Theme.text2 }
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.drawsBackground = false; scroll.borderType = .noBorder
        for view in [intro, scroll, status] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Por resolver")
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { followUp?.invalidate() }
    override var isFlipped: Bool { true }

    func reload() {
        conflicts = read()
        intro.stringValue = conflicts.isEmpty ? "No queda nada por resolver."
            : "Lo que no cuadra entre Deep Work y Google. Elige uno a uno: nada cambia hasta que pulsas."
        rows.forEach { $0.removeFromSuperview() }
        rows = conflicts.map { conflict in
            let row = Row(title: Self.title(conflict), when: Self.when(conflict.start, conflict.end, calendar), why: Self.why(conflict, calendar),
                          choices: conflict.choices.map { choice in (Self.name(choice, conflict), { [weak self] in self?.choose(conflict, choice) }) })
            list.addSubview(row); return row
        }
        onCount(conflicts.count); needsLayout = true
    }
    /// Rebuilt only if something changed: a press never lands on a row that moved for nothing.
    private func reloadIfChanged() {
        let fresh = read()
        func key(_ all: [CalendarSyncConflict]) -> [String] { all.map { "\($0.id)|\($0.finding)|\($0.event?.fingerprint ?? "")" } }
        guard key(fresh) != key(conflicts) else { return }
        // One he had sent is back: what it said is no longer true.
        if fresh.count > conflicts.count { status.stringValue = "" }
        reload()
    }

    private func choose(_ conflict: CalendarSyncConflict, _ choice: CalendarSyncConflict.Choice) {
        let text: String
        do {
            try resolve(conflict, choice)
            chosen = true; reload()
            text = conflicts.contains { $0.id == conflict.id } ? "«\(Self.title(conflict))» sigue por resolver."
                : choice == .leave ? "«\(Self.title(conflict))» se queda como está en Google." : "«\(Self.title(conflict))»: apuntado. Sale hacia Google en cuanto se pueda."
            // Google may still refuse it: it would be back in the list.
            follow()
        } catch { reload(); text = error.localizedDescription }
        status.stringValue = text; needsLayout = true
        NSAccessibility.post(element: status, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: Words

    static func title(_ conflict: CalendarSyncConflict) -> String { conflict.title.isEmpty ? "Sesión sin título" : conflict.title }
    static func when(_ start: String, _ end: String, _ calendar: Calendar) -> String {
        guard let start = CalendarDates.parse(start), let end = CalendarDates.parse(end) else { return "" }
        return DesktopOrganizer.whenText(start, end, allDay: false, calendar: calendar)
    }
    static func when(_ event: CalendarEvent, _ calendar: Calendar) -> String {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return "otro día" }
        return DesktopOrganizer.whenText(start, end, allDay: event.allDay, calendar: calendar).lowercased()
    }
    /// Only what is known: an event not found where it was may be anywhere else.
    static func why(_ conflict: CalendarSyncConflict, _ calendar: Calendar) -> String {
        let deleted = conflict.deleting ? "Lo borraste en Deep Work. " : ""
        switch conflict.finding {
        case .unread: return deleted + "No se ha podido leer ese día en Google."
        case .taken: return deleted + "Su bloque de Google ya tiene las horas de otra sesión."
        case .never: return deleted + "No está en Google. " + said(conflict)
        case .gone: return deleted + "Su evento no está en su calendario a la hora que tenía."
        case .guests: return deleted + "Su evento de Google tiene invitados o sala, o no es tuyo: Deep Work no lo cambia."
        case .there:
            // As it was written, and still waiting: what Google said is what there is to say.
            guard let event = conflict.event, !conflict.changes.isEmpty else { return deleted + said(conflict) }
            let parts = [conflict.changes.contains(.hours) ? "es " + when(event, calendar) : nil, conflict.changes.contains(.title) ? "se llama «\(event.title)»" : nil,
                         conflict.changes.contains(.notes) ? "tiene otras notas" : nil].compactMap { $0 }
            return deleted + "Ahora en Google " + ListFormatter.spanish(parts) + "."
        }
    }
    private static func said(_ conflict: CalendarSyncConflict) -> String { conflict.message.hasSuffix(".") ? conflict.message : conflict.message + "." }
    static func name(_ choice: CalendarSyncConflict.Choice, _ conflict: CalendarSyncConflict) -> String {
        switch choice {
        case .leave: return conflict.finding == .there ? "Dejar el de Google" : "Dejarlo así"
        case .replace: return "Poner lo de Deep Work"
        case .apart: return "Crear un evento aparte"
        case .remove: return "Borrarlo en Google"
        case .restore: return "Volver a lo previsto"
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        chosen = false; follow()
    }
    private func follow() {
        followUp?.invalidate(); followUp = nil; followUps = 0
        guard window != nil else { return }
        followUp = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.window != nil, self.followUps < 20, self.chosen || self.conflicts.contains(where: { $0.finding == .unread }) else { timer.invalidate(); return }
                self.followUps += 1; self.reloadIfChanged()
            }
        }
    }
    override func layout() {
        super.layout()
        let width = bounds.width - 48
        intro.frame = NSRect(x: 24, y: 16, width: width, height: 18)
        status.frame = NSRect(x: 24, y: bounds.height - 34, width: width, height: 18)
        scroll.frame = NSRect(x: 0, y: 46, width: bounds.width, height: max(0, bounds.height - 46 - 44))
        list.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(scroll.frame.height, CGFloat(rows.count) * Row.height))
        for (index, row) in rows.enumerated() { row.frame = NSRect(x: 24, y: CGFloat(index) * Row.height, width: width, height: Row.height) }
    }

    final class Rows: NSView { override var isFlipped: Bool { true } }

    final class Row: NSView {
        static let height: CGFloat = 78
        let title: NSTextField, when: NSTextField, why: NSTextField
        let buttons: [SettingsLinkButton]
        init(title: String, when: String, why: String, choices: [(name: String, action: () -> Void)]) {
            self.title = NSTextField(labelWithString: title); self.when = NSTextField(labelWithString: when); self.why = NSTextField(labelWithString: why)
            buttons = choices.map { choice in
                let button = SettingsLinkButton(title: choice.name, label: "\(choice.name): \(title), \(when)", quiet: false)
                button.handler = choice.action; return button
            }
            super.init(frame: .zero)
            self.title.font = .systemFont(ofSize: 13, weight: .medium); self.title.textColor = Theme.text
            for label in [self.when, self.why] { label.font = .systemFont(ofSize: 12); label.textColor = Theme.text2 }
            for label in [self.title, self.when, self.why] { label.lineBreakMode = .byTruncatingTail; label.toolTip = label.stringValue; addSubview(label) }
            buttons.forEach(addSubview)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func layout() {
            super.layout()
            var right = bounds.width
            for button in buttons.reversed() {
                button.sizeToFit()
                right -= button.frame.width
                button.frame.origin = NSPoint(x: right, y: 10)
                right -= 8
            }
            title.frame = NSRect(x: 0, y: 10, width: max(0, right - 8), height: 18)
            when.frame = NSRect(x: 0, y: 30, width: max(0, right - 8), height: 16)
            why.frame = NSRect(x: 0, y: 49, width: bounds.width, height: 16)
        }
        override func draw(_ dirtyRect: NSRect) { Theme.hair.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill() }
    }
}

private extension ListFormatter {
    static func spanish(_ parts: [String]) -> String {
        parts.count < 2 ? parts.joined() : parts.dropLast().joined(separator: ", ") + " y " + parts.last!
    }
}

extension DesktopOrganizer {
    /// Nil when there is nothing to resolve.
    func conflictsView() -> CalendarConflictsView? {
        let runtime = runtime
        guard !runtime.calendar.syncConflicts.isEmpty else { return nil }
        return CalendarConflictsView(calendar: calendar, read: { runtime.calendar.syncConflicts }) { conflict, choice in
            // A change of the session still on its way to the ledger goes first.
            runtime.settleNow()
            try runtime.calendar.resolveSyncConflict(conflict, choice)
            // The rest that are waiting say so in their own rows, and so does this one if it is still there.
            do { try runtime.replay() } catch CalendarFailure.conflict { runtime.onChange() } catch { runtime.onError(error); runtime.onChange() }
        }
    }
}
