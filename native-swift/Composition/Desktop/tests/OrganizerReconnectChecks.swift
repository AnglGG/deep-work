import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
@testable import PlannerUI
@testable import AppShell

/// Reconectar: a revoked Google sign-in shows «Reconectar Google», keeps the last events «sin actualizar» and
/// read-only, and «Reconectar» runs the service sign-in (the OAuth flow in production) and reads again.
@MainActor func organizerReconnectChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, screen = organizer.screen, service = fixture.service
    let lunch = fixture.event("Comida", fixture.at(14), fixture.at(15), guests: true, foreign: true)
    var meeting = fixture.event("Reunión CutMax", fixture.at(16), fixture.at(17), guests: true, foreign: true); meeting.meetURL = "https://meet.google.com/abc"
    // Later today.
    let block = fixture.event("Escribir memoria", fixture.at(18), fixture.at(19))
    service.events = [lunch, meeting, block]; service.signsIn = true
    organizer.render()
    try check("Signed in: no notice and current events", screen.barNotice == nil && !screen.planner.state.items.contains(where: \.stale))

    // A read still on its way (a calendar read for the first time) keeps what was on screen, as current, and says so quietly.
    service.loading = true
    organizer.render()
    let waiting = screen.planner.state.items
    try check("While Google is loading the events stay as they were and the bar says «Sincronizando calendario…»",
              screen.barNotice == .syncing && screen.notice.quiet && !waiting.contains(where: \.stale) && [lunch, meeting, block].allSatisfy { event in waiting.contains { $0.id == event.eventID } })
    service.loading = false
    organizer.render()

    // The Mac's other calendars are only an old copy: its own line says so, and goes with it.
    service.outdated = "macOS no contesta"
    organizer.render()
    let old = screen.detail
    service.outdated = nil
    organizer.render()
    try check("An old copy of the Mac's calendars has its line in the sync detail while it lasts",
        old.contains("Calendarios del Mac") && old.contains("macOS no contesta") && !screen.detail.contains("Calendarios del Mac"))
    let synced = service.synced
    screen.onRetry()
    try check("«Reintentar» asks the calendar again too", service.synced == synced + 1)

    // The token is revoked: Google's store forgets it and the service loses access.
    service.permission = .unknown
    organizer.render()
    let items = screen.planner.state.items
    try check("A revoked Google sign-in shows «Reconectar Google» in the bar", screen.barNotice == .reconnect
        && screen.notice.title == "Reconectar Google" && !screen.notice.isHidden)
    try check("The last events stay, dashed grey «Google · sin actualizar» and read-only", items.first { $0.id == lunch.eventID }.map {
        $0.stale && !$0.editable && $0.account == "Google · sin actualizar"
    } ?? false && items.first { $0.id == meeting.eventID }?.account == "Google · sin actualizar · Meet")
    try check("Blocks keep showing but cannot be changed or opened in the editor", items.first { $0.id == block.eventID }.map { !$0.editable } ?? false
        && organizer.blockDetail(block.eventID)?.editable == false)
    organizer.editBlock(block.eventID)
    try check("⌘E does nothing while Google is not reachable", screen.blockEditor == nil)
    try check("The detail names Google's state", organizer.screen.detail.contains("Google necesita volver a entrar"))

    // The pill opens the popover with when the events were last read.
    screen.notice.handler()
    try check("The pill opens «Google necesita volver a entrar» with Reconectar and Ahora no", screen.reconnectOpen && !screen.reconnectBox.isHidden
        && screen.reconnectBox.body.contains("sin actualizar desde hoy a las ") && screen.reconnectBox.reconnect.title == "Reconectar"
        && screen.reconnectBox.later.title == "Ahora no")
    screen.reconnectBox.later.handler()
    try check("«Ahora no» closes the popover and keeps the pill", !screen.reconnectOpen && screen.barNotice == .reconnect)
    try check("Since: ayer and other days", organizer.sinceText(fixture.at(23, 10).addingTimeInterval(-86400)) == "ayer a las 23:10"
        && organizer.sinceText(Calendar.current.date(byAdding: .day, value: -5, to: fixture.at(18))!).hasPrefix("el "))

    // «Reconectar»: the sign-in runs, then everything is current again.
    let asked = service.requests
    screen.notice.handler(); screen.reconnectBox.reconnect.handler()
    try check("«Reconectar» runs the sign-in once and reads Google again", service.requests == asked + 1 && service.permission == .fullAccess
        && screen.barNotice == nil && !screen.reconnectOpen && !screen.planner.state.items.contains(where: \.stale)
        && screen.planner.state.items.first { $0.id == block.eventID }?.editable == true)

    // A sign-in that does not finish keeps the pill.
    service.permission = .denied
    organizer.render()
    try check("A failed sign-in keeps «Reconectar Google»", screen.barNotice == .reconnect)
}
