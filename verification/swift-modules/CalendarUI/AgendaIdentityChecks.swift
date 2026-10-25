import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func agendaIdentityChecks(_ root: URL, _ checks: Checks) throws {
    let settings = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
    service.events = (0..<20).map { index in
        var value = event("Bloque \(index)", offset: Double(index * 1800), minutes: 25)
        value.eventID = "long-\(index)"; return value
    }
    let calendar = try controller(settings, service, sessions, clock); calendar.refreshAgenda()
    let agenda = CalendarAgendaView(controller: calendar, onStart: { _ in })
    agenda.frame.size = NSSize(width: 356, height: 340)
    let window = NSWindow(contentRect: agenda.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = agenda; agenda.layoutSubtreeIfNeeded()
    let row = agenda.rows[8], heading = agenda.headers[0]
    agenda.scroll.contentView.scroll(to: NSPoint(x: 0, y: row.frame.minY + 7))
    window.makeFirstResponder(row.kind)
    let offset = agenda.scroll.contentView.bounds.origin
    agenda.refreshButton.performClick(nil); agenda.layoutSubtreeIfNeeded()
    try checks.check("Long agenda refresh retains offset, row, heading and focus", agenda.scroll.contentView.bounds.origin == offset && agenda.rows[8] === row && agenda.headers[0] === heading && window.firstResponder === row.kind)
    agenda.setDark(true); agenda.layoutSubtreeIfNeeded()
    try checks.check("Agenda theme retains scroll and identities", agenda.scroll.contentView.bounds.origin == offset && agenda.rows[8] === row && agenda.headers[0] === heading)
    service.events[8].title = "Título externo actualizado"
    service.events.removeFirst()
    calendar.refreshAgenda(); agenda.render(); agenda.layoutSubtreeIfNeeded()
    try checks.check("Changed agenda content retains occurrence node and viewport anchor", agenda.rows[7] === row && row.event.title == "Título externo actualizado" && agenda.scroll.contentView.bounds.minY == row.frame.minY + 7 && window.firstResponder === row.kind)
    try snapshot(agenda, root.appendingPathComponent("agenda-long-refreshed.png"))
    agenda.setExpanded(false); agenda.setExpanded(true); agenda.layoutSubtreeIfNeeded()
    try checks.check("Agenda disclosure preserves its long-list position", agenda.scroll.contentView.bounds.minY == row.frame.minY + 7)
    var tomorrow = event("Bloque de mañana", offset: 86400, minutes: 25); tomorrow.eventID = "tomorrow-identity"
    service.events.append(tomorrow); calendar.refreshAgenda(); agenda.render(); agenda.layoutSubtreeIfNeeded()
    let tomorrowHeader = agenda.headers.last!
    clock.now += 86400000; calendar.refreshAgenda(); agenda.render(); agenda.layoutSubtreeIfNeeded()
    try checks.check("Day header identity survives Mañana becoming Hoy", agenda.headers.first === tomorrowHeader && tomorrowHeader.stringValue == "Hoy")
    try checks.check("Agenda list fixture stays hidden", !window.isVisible && !NSApp.isActive)
}
