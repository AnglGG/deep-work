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
    agenda.setExpanded(false)
    service.events[7].title = "Cambio mientras está cerrada"
    calendar.refreshAgenda(); agenda.render()
    try checks.check("Collapsed agenda retains nodes without rebuilding content", row.event.title == "Título externo actualizado")
    agenda.setExpanded(true); agenda.layoutSubtreeIfNeeded()
    try checks.check("Reopening agenda reads changed content", row.event.title == "Cambio mientras está cerrada")
    try checks.check("Agenda disclosure preserves its long-list position", agenda.scroll.contentView.bounds.minY == row.frame.minY + 7)
    var tomorrow = event("Bloque de mañana", offset: 86400, minutes: 25); tomorrow.eventID = "tomorrow-identity"
    service.events.append(tomorrow); calendar.refreshAgenda(); agenda.render(); agenda.layoutSubtreeIfNeeded()
    let tomorrowHeader = agenda.headers.last!
    clock.now += 86400000; calendar.refreshAgenda(); agenda.render(); agenda.layoutSubtreeIfNeeded()
    try checks.check("Day header identity survives Mañana becoming Hoy", agenda.headers.first === tomorrowHeader && tomorrowHeader.stringValue == "Hoy")
    try checks.check("Agenda list fixture stays hidden", !window.isVisible && !NSApp.isActive)
}

func timelineIdentityChecks(_ checks: Checks) throws {
    let settings = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
    var spanning = event("Evento de dos días", minutes: 1560)
    spanning.eventID = "spanning"
    service.events = [spanning]
    let calendar = try controller(settings, service, sessions, clock)
    calendar.setRange(CalendarDates.parse(spanning.start)!, week: true); calendar.refresh()
    let screen = CalendarScreen(controller: calendar)
    screen.frame.size = NSSize(width: 760, height: 660)
    // Construction starts compact; request Week after assigning its supported width.
    calendar.setRange(CalendarDates.parse(spanning.start)!, week: true); calendar.refreshSchedule()
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen
    screen.render(); screen.layoutSubtreeIfNeeded()
    let nodes = screen.timeline.nodes
    try checks.check("Multiday occurrence has distinct day controls", nodes.count >= 2
        && Set(nodes.map(ObjectIdentifier.init)).count == nodes.count)
    let focused = nodes[0]; window.makeFirstResponder(focused)
    let offset = NSPoint(x: 0, y: 300); screen.scroll.contentView.scroll(to: offset)
    screen.render(); screen.layoutSubtreeIfNeeded()
    try checks.check("Timeline refresh preserves unchanged nodes focus and scroll", screen.timeline.nodes[0] === focused
        && window.firstResponder === focused && screen.scroll.contentView.bounds.origin == offset)
    service.events[0].title = "Cambio externo real"; calendar.refreshSchedule(); screen.render()
    try checks.check("Timeline reuse never hides changed external content", screen.timeline.nodes.allSatisfy {
        $0.event.title == "Cambio externo real" && !nodes.contains($0) })
}
