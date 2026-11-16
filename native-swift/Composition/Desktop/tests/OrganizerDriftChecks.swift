import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import AssistantDomain
@testable import AssistantUI
@testable import AppShell

/// The day drifting from its plan, offered on its own: a block left behind shows «Vas 2 h tarde · Reajustar»,
/// which opens «Planificar mi día» with the rest of today moved; saving writes Google and offers «Día reajustado ·
/// Deshacer», discarding silences it, a new meeting on a block brings it back and a deep session holds it.
@MainActor func organizerDriftChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Drift fixture starts", try fixture.start())
    let organizer = fixture.organizer, screen = organizer.screen, composer = organizer.composer, service = fixture.service
    let shell = fixture.app.shell!
    let t1 = fixture.taskID("t1")
    func saved() -> Bool { if case .saved = composer.proposals.saving { true } else { false } }
    func start(_ id: String) -> String? { service.events.first { $0.eventID == id }?.start }

    // 14:00: «Práctica 4 de Redes» was planned 12:00–13:00 and never started; a call is planned at 15:00.
    let late = fixture.event("Práctica 4 de Redes", fixture.at(12), fixture.at(13), url: OrganizerPlan.blockURL(taskID: t1))
    let call = fixture.event("Llamada", fixture.at(15), fixture.at(15, 30))
    service.events = [late, call]
    organizer.render()
    try check("A block not started 40 min after its time shows «Vas 2 h tarde · Reajustar» in the bar",
              screen.barNotice == .drift("Vas 2 h tarde") && screen.notice.title == "Vas 2 h tarde · Reajustar" && !screen.notice.isHidden && !screen.notice.quiet)
    try check("Nothing is written until Ángel accepts", start(late.eventID) == CalendarDates.text(fixture.at(12)))
    let url = root.appendingPathComponent("organizer-drift.png")
    try fixture.render(NSSize(width: 1440, height: 900), to: url)
    try check("The bar with the drift pill renders", FileManager.default.fileExists(atPath: url.path))

    screen.notice.handler()
    try check("«Reajustar» opens «Planificar mi día» with the rest of today already moved",
              spin { composer.flow == .replan && composer.proposals.proposal != nil } && screen.aiOpen
                && composer.proposals.proposal?.items.contains { $0.kind == .moveBlock && $0.blockID == late.eventID && $0.start == fixture.at(14) } == true
                && composer.messages.last?.text.contains("«Práctica 4 de Redes» debía empezar hace 2 h.") == true)
    composer.proposals.save()
    try check("Accepting moves the block in Google and offers «Día reajustado · Deshacer»",
              spin { saved() } && start(late.eventID) == CalendarDates.text(fixture.at(14))
                && shell.view.notice.stringValue == "Día reajustado." && !shell.view.undoButton.isHidden)
    organizer.render()
    try check("Once accepted the pill goes", screen.barNotice == nil)
    shell.undoNotice()
    try check("«Deshacer» puts the block back, and the answered reason does not come back",
              spin { start(late.eventID) == CalendarDates.text(fixture.at(12)) } && { organizer.render(); return screen.barNotice == nil }())

    // A meeting lands on the call: a new reason.
    let meeting = fixture.event("Reunión equipo", fixture.at(15), fixture.at(16), guests: true, foreign: true)
    service.events.append(meeting)
    organizer.render()
    try check("A meeting on a block still ahead shows «“Reunión equipo” pisa tu plan»", screen.barNotice == .drift("«Reunión equipo» pisa tu plan"))
    let previous = composer.proposals.proposal
    screen.notice.handler()
    _ = spin { composer.proposals.proposal != nil && composer.proposals.proposal != previous }
    try check("The plan moves the call after the meeting", composer.proposals.proposal?.items
        .contains { $0.kind == .moveBlock && $0.blockID == call.eventID && $0.start == fixture.at(16) } == true)
    composer.proposals.onDiscard()
    organizer.render()
    try check("«Descartar» silences it and writes nothing", screen.barNotice == nil && start(call.eventID) == CalendarDates.text(fixture.at(15)))

    // During a deep session the pill waits.
    let other = fixture.event("Repaso", fixture.at(17), fixture.at(18))
    service.events.append(other)
    service.events.append(fixture.event("Dentista", fixture.at(17, 30), fixture.at(18, 30), foreign: true))
    organizer.startSession(title: "Escribir capítulo", minutes: 60, kind: "deep", taskID: nil)
    organizer.render()
    try check("A deep session holds the pill", fixture.runtime.sessions.snapshot().active != nil && screen.barNotice == nil)
    try fixture.runtime.commands.finish()
    organizer.render()
    try check("When the session ends the pill appears", screen.barNotice == .drift("«Dentista» pisa tu plan"))
}
