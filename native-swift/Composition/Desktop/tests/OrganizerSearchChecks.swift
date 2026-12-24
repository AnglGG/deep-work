import AppKit
@testable import AppShell
import CalendarDomain
@testable import CaptureUI
import CaptureDomain
@testable import DesktopComposition
@testable import PlannerUI
import RoutinesDomain

/// «/» and ⌘F find the blocks and events too, and take the window to them.
@MainActor func organizerSearchChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root.appendingPathComponent("state")), organizer = fixture.organizer, capture = organizer.capture, planner = organizer.screen.planner
    try check("search: the organizer starts", try fixture.start())
    let calendar = organizer.calendar
    // By the clock on the wall: tomorrow, here, is the day the hour changes.
    func at(_ day: Int, _ hour: Double) -> Date {
        let whole = calendar.date(byAdding: .day, value: day + Int(hour / 24), to: fixture.today)!, minutes = Int(hour.truncatingRemainder(dividingBy: 24) * 60)
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: whole)!
    }
    func add(_ title: String, _ day: Int, _ hour: Double, _ length: Double = 1, series: String = "", change: (inout CalendarEvent) -> Void = { _ in }) -> String {
        var event = fixture.event(title, at(day, hour), at(day, hour + length), foreign: !series.isEmpty)
        event.seriesID = series; event.recurrent = !series.isEmpty; change(&event)
        fixture.service.events.append(event); return event.eventID
    }
    let demo = add("Presentación de Estudio", 3, 19, 2), past = add("Repasar Obra de teatro", -6, 9), trip = add("Viaje a Sevilla", 9, 0, 24) { $0.allDay = true }
    for day in -20..<20 { _ = add("Daily de Tienda", day, 9.5, 0.5, series: "daily") }
    _ = add("Presentación cancelada", 2, 10) { $0.cancelled = true }
    _ = add("Preparar la presentación", 0, 16); _ = add("Comer", 0, 14); _ = add("Fútbol", 3, 17, 1.5)
    fixture.window.window.setContentSize(NSSize(width: 1440, height: 900)); organizer.render(); fixture.window.window.layoutIfNeeded()
    func shot(_ view: NSView, _ name: String) throws { organizer.screen.drawsWindowButtons = true; try snapshot(view, root.appendingPathComponent(name + ".png")) }
    func panel(_ name: String) throws { capture.setFrameSize(NSSize(width: 600, height: capture.preferredHeight)); capture.appearance = NSAppearance(named: .darkAqua); try shot(capture, name) }

    var presented = 0; organizer.presentCapture = { _ in presented += 1 }
    let menu = fixture.app.shell.makeMenu().items.compactMap(\.submenu).first { $0.title == "Edición" }
    let find = menu?.items.first { $0.title == "Buscar…" }
    find.map { _ = $0.target?.perform($0.action, with: $0) }
    try check("search: «Buscar…» (⌘F) in Edición opens the same field with its «/»", find?.keyEquivalent == "f" && find?.keyEquivalentModifierMask == .command && presented == 1 && capture.text == "/")
    try shot(fixture.app.shell.view, "1-antes-de-buscar"); try panel("2-buscar")
    capture.text = "/presentacion"
    try check("search: blocks as the calendar has them, without the cancelled one", capture.lines.map(\.title) == ["Preparar la presentación", "Presentación de Estudio"]
        && capture.lines[0].detail == "hoy · 16:00" && capture.lines[1].detail.hasSuffix(" · 19:00"))
    try panel("3-resultados")
    capture.text = "/daily"
    try check("search: forty days of the same meeting are one row, its next day (\(capture.lines.map { $0.title + " | " + $0.detail }))", capture.lines.map(\.title) == ["Daily de Tienda"] && capture.lines[0].detail == "mañana · 9:30")
    try panel("4-serie")
    capture.text = "/presupuesto"
    try check("search: a task is found as before", capture.lines.map(\.title) == ["Revisar presupuesto"] && capture.lines[0].detail == "Todoist · Tienda")

    let mode = organizer.mode, anchor = organizer.anchor
    capture.text = "/estudio"; capture.confirm()
    func seen(_ id: String) -> Bool { planner.grid.itemViews[id].map { planner.scroll.documentVisibleRect.contains($0.frame) } ?? false }
    try check("search: ⏎ takes the window to its day, with the block whole in sight, chosen and with the keyboard", calendar.isDate(organizer.anchor, inSameDayAs: at(3, 0)) && organizer.mode == .day
        && planner.selectedID == demo && seen(demo) && fixture.window.window.firstResponder === planner.grid && capture.text.isEmpty)
    try shot(fixture.app.shell.view, "5-en-su-dia")
    func esc() { _ = fixture.app.shell.view.keyFirst(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!) }
    esc(); esc()
    try check("search: esc lets it go and esc again comes back to where one was", planner.selectedID == nil && organizer.mode == mode && calendar.isDate(organizer.anchor, inSameDayAs: anchor))
    organizer.openCapture(searching: true); capture.text = "/teatro"; capture.confirm()
    try check("search: what has passed is found too", planner.selectedID == past && seen(past) && calendar.isDate(organizer.anchor, inSameDayAs: at(-6, 0)))
    organizer.openCapture(searching: true); capture.text = "/sevilla"
    let whole = capture.lines.first?.detail ?? ""
    capture.confirm()
    try check("search: an all-day event says so and opens its card in its day", whole.hasSuffix(" · todo el día") && planner.card?.detail.id == trip && calendar.isDate(organizer.anchor, inSameDayAs: at(9, 0)))
    planner.closeDetail()

    // Google asks to sign in again: the days already read are still found.
    organizer.anchor = fixture.today; organizer.render(); fixture.service.readDenied = true
    organizer.openCapture(searching: true); capture.text = "/estudio"
    try check("search: without Google, what was already read", capture.lines.map(\.title) == ["Presentación de Estudio"])
    fixture.service.readDenied = false

    let titles = ["Daily de equipo", "Comer con Ana", "Práctica de Danza", "Llamada de ventas"]
    fixture.service.events = (0..<2000).map { let start = at($0 % 120 - 30, Double(8 + $0 / 120 % 14)); return fixture.event(titles[$0 % 4] + " \($0 % 50)", start, start.addingTimeInterval(3600), foreign: $0 % 3 == 0) }
    organizer.openCapture()
    var times: [Double] = []
    for text in ["/", "/l", "/ll", "/llam", "/llamada 7"] { let start = Date(); capture.text = text; capture.layoutSubtreeIfNeeded(); times.append(Date().timeIntervalSince(start) * 1000) }
    try check("search: measured with 2000 events, opening «/» and then each key: " + times.map { String(format: "%.1f", $0) }.joined(separator: " · ") + " ms", capture.lines.count > 1)
    capture.reset()

    // Half written, and the app closed: the next one has it, with its link, though something else is in front by now.
    let file = organizer.services.directory.appendingPathComponent("captura.json")
    organizer.openCapture(); capture.link = CaptureLink(url: "https://example.com/a", title: "Una página"); capture.text = "Llamar a Ana"; capture.chosenPriority = 2
    let onDisk = try JSONDecoder().decode(CaptureDraft.self, from: Data(contentsOf: file))
    capture.onDraft = { _ in }; capture.reset(); organizer.connectCapture()
    try check("capture: what was being written is on disk, and there again after opening", onDisk.text == "Llamar a Ana" && capture.text == "Llamar a Ana" && capture.chosenPriority == 2 && capture.link?.url == "https://example.com/a")
    organizer.openCapture(); try check("capture: opened again it keeps its own link", capture.link?.title == "Una página" && capture.text == "Llamar a Ana")
    let place = organizer.services.createIn, sources = organizer.services.sources; organizer.services.createIn = nil; organizer.services.sources = []; capture.confirm()
    try check("capture: with nowhere to save it, it stays", capture.text == "Llamar a Ana" && FileManager.default.fileExists(atPath: file.path))
    organizer.services.createIn = place; organizer.services.sources = sources; capture.confirm()
    try check("capture: saved, it is gone from the disk", capture.text.isEmpty && !FileManager.default.fileExists(atPath: file.path) && spin { fixture.source.items.values.contains { $0.title == "Llamar a Ana" } })
    try check("search: nothing is shown or activated", !fixture.window.window.isVisible && !NSApp.isActive)
}
