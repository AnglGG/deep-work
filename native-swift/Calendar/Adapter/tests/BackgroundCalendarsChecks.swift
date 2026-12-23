import Foundation
import CalendarDomain
import Infrastructure
import Sessions
@testable import CalendarAdapter

/// Another account of this Mac that takes its time, as macOS does.
private final class SlowMac: CalendarBackend, CalendarSourceIdentifying, @unchecked Sendable {
    var onChange: () -> Void = {}
    var events: [CalendarEvent] = [], calls = 0, onMain = 0, fails = false, uni = true, none = false, allowed = true, cal = "ek-cal"
    private let gate = DispatchSemaphore(value: 0)
    /// Lets one reading answer.
    func answer() { gate.signal() }
    func sourceIdentifier(calendarID: String) -> String? { calendarID.hasPrefix("ek-uni") ? "icloud" : "google" }
    func calendars() throws -> [CalendarOption] {
        calls += 1; if Thread.isMainThread { onMain += 1 }
        gate.wait()
        if fails { throw CalendarFailure.unavailable("no") }
        if none { return [] }
        let all = [CalendarOption(id: cal, title: "Deep Work pruebas", source: "Google"), CalendarOption(id: "ek-primary", title: "me@example.com", source: "Google"),
                CalendarOption(id: "ek-uni", title: "Universidad", source: "iCloud")]
        return all.filter { uni || $0.id != "ek-uni" }
    }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        if Thread.isMainThread { onMain += 1 }
        return events.filter { calendarIDs.contains($0.calendarID) }
    }
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent { throw CalendarFailure.permission }
    func delete(_ value: CalendarEvent) throws { throw CalendarFailure.permission }
}

/// The other accounts never make the window wait, and what has not been read says so: not an empty day, not a missing permission.
func backgroundCalendarsChecks(_ root: URL, _ checks: Checks) throws {
    let folder = root.appendingPathComponent("mac-calendars"), file = folder.appendingPathComponent("mac-calendars.json")
    let day = Calendar.current.startOfDay(for: Date()), end = day.addingTimeInterval(86400)
    func event(_ title: String, _ hour: Double) -> CalendarEvent {
        var value = CalendarEvent(eventID: title, calendarID: "ek-uni", title: title, start: CalendarDates.text(day.addingTimeInterval(hour * 3600)), end: CalendarDates.text(day.addingTimeInterval(hour * 3600 + 3600)))
        value.externalID = title; return value
    }
    let google = FakeGoogle(), credentials = MemoryCredentials()
    let fromGoogle: [String: Any] = ["id": "g1", "etag": "\"1\"", "status": "confirmed", "summary": "De Google", "organizer": ["self": true],
        "start": ["dateTime": CalendarDates.text(day.addingTimeInterval(15 * 3600))], "end": ["dateTime": CalendarDates.text(day.addingTimeInterval(16 * 3600))]]
    func launch(_ mac: SlowMac, patience: TimeInterval = 15, visible: [String] = ["ek-cal", "ek-uni"], names: URL? = nil) throws -> (service: EventKitCalendarService, controller: CalendarController, notices: () -> Int) {
        let service = makeGoogleCalendarService(store: credentials, transport: google, local: { BackgroundCalendars(file: file, patience: patience, permitted: { mac.allowed }) { mac } }, pollInterval: nil, names: names)
        let store = root.appendingPathComponent("mac-calendars-\(UUID().uuidString)"), sessions = try makeSessions(storage: CompatibleDocument.open(directory: store).sessions(), clock: Clock())
        let controller = try makeCalendarController(directory: store, service: service, reading: sessions, metadata: sessions)
        try controller.configure(enabled: true, destination: "ek-cal", visibleIDs: visible)
        var notices = 0
        controller.onChange = { _ in notices += 1 }
        return (service, controller, { notices })
    }
    func spin(_ done: () -> Bool) { let limit = Date().addingTimeInterval(5); while !done(), Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) } }
    func titles(_ query: CalendarQuery) -> [String] { query.events.map(\.title) }

    var app = try launch(SlowMac())
    func day1() -> CalendarQuery { app.controller.events(in: CalendarRange(start: day, end: end)) }

    // The first launch ever: nothing is known.
    let first = SlowMac(); first.events = [event("Clase", 9)]
    app = try launch(first)
    let began = Date(), unread = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("Mac calendars never read: the day says it is loading, at once, not empty nor without permission",
        unread.status == "loading" && unread.error.isEmpty && unread.warning.isEmpty && inTime(Date().timeIntervalSince(began), under: 1))
    var seen = app.notices(); first.answer(); spin { app.notices() > seen }
    // The list is known; the events of the day are asked for now.
    seen = app.notices(); var query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("With the list and not the events the day is still loading: without them it would pass for one with free hours", query.status == "loading")
    first.answer(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("Read, the other account's events are there and nothing is under way", titles(query) == ["Clase"] && !query.syncing && first.onMain == 0)
    let calls = first.calls
    for offset in -10..<30 { _ = app.controller.events(in: CalendarRange(start: day.addingTimeInterval(Double(offset) * 86400), end: day.addingTimeInterval(Double(offset + 1) * 86400))) }
    try checks.check("Going from day to day asks macOS nothing", first.calls == calls)

    // A change made in Calendar: the old day stays until the new one is here.
    first.events = [event("Clase", 9), event("Tutoría", 12)]; seen = app.notices(); first.onChange(); RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("While a change is read the day keeps what it had, said to be under way", titles(query) == ["Clase"] && query.syncing)
    first.answer(); spin { app.notices() > seen }
    try checks.check("…and then has it", titles(app.controller.events(in: CalendarRange(start: day, end: end))) == ["Clase", "Tutoría"])

    // The next launch: the last reading from its first frame, until macOS answers.
    spin { (try? JSONDecoder().decode(BackgroundCalendars.Reading.self, from: Data(contentsOf: file)))?.events.count == 2 }
    let second = SlowMac(); second.events = [event("Tutoría", 12)]
    app = try launch(second)
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("The next launch shows the last reading before macOS answers", titles(query) == ["Clase", "Tutoría"] && query.syncing && query.warning.isEmpty)
    seen = app.notices(); second.answer(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("…and what macOS says after", titles(query) == ["Tutoría"] && !query.syncing && second.onMain == 0)
    try checks.check("Its copy is only his to read", try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)

    try checks.rejects("The copy of a Mac calendar takes no writing") {
        _ = try app.service.save(CalendarEvent(calendarID: "ek-uni", title: "x", start: CalendarDates.text(day), end: CalendarDates.text(day.addingTimeInterval(60))), replacing: nil)
    }
    func saved() -> BackgroundCalendars.Reading? { try? JSONDecoder().decode(BackgroundCalendars.Reading.self, from: Data(contentsOf: file)) }

    // macOS never answers: the waiting ends, the copy stays and says that it is one; when it answers at last, that is over.
    let mute = SlowMac(); mute.events = [event("Tutoría", 12), event("Examen", 16)]
    app = try launch(mute, patience: 0.2); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    seen = app.notices(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("macOS silent: no «syncing» for ever, and the copy is said to be one", titles(query) == ["Tutoría"] && !query.syncing && query.outdated != nil)
    seen = app.notices(); mute.answer(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    try checks.check("…until it answers", titles(query) == ["Tutoría", "Examen"] && !query.syncing && query.outdated == nil)

    // Silent, and a month that the copy does not have: it is not a whole one either.
    spin { saved()?.events.count == 2 }
    let deaf = SlowMac()
    app = try launch(deaf, patience: 0.2); seen = app.notices(); _ = day1(); spin { app.notices() > seen }
    let beyond = app.controller.events(in: CalendarRange(start: day.addingTimeInterval(300 * 86400), end: day.addingTimeInterval(301 * 86400)))
    try checks.check("Silent, a day that the copy does not have lacks something; one that it has is an old copy", beyond.status == "error" && beyond.outdated?.contains("faltan") == true
        && day1().status == "ready" && titles(day1()) == ["Tutoría", "Examen"] && day1().outdated?.contains("último") == true)

    // A calendar deleted in the Mac with the app closed.
    spin { saved()?.events.count == 2 }
    let without = SlowMac(); without.uni = false
    app = try launch(without); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    seen = app.notices(); without.answer(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    spin { saved()?.events.isEmpty == true }
    try checks.check("A calendar deleted meanwhile goes, from the day, the list and the copy", titles(query).isEmpty && !app.controller.calendars.contains { $0.id == "ek-uni" }
        && saved()?.events.isEmpty == true && saved()?.calendars.contains { $0.option.id == "ek-uni" } == false)

    // One he no longer shows is not kept either, and it comes back when he does.
    let back = SlowMac(); back.events = [event("Clase", 9)]
    app = try launch(back); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    seen = app.notices(); back.answer(); spin { app.notices() > seen }
    if app.controller.events(in: CalendarRange(start: day, end: end)).status == "loading" { back.answer() }
    spin { saved()?.events.count == 1 }
    let hidden = SlowMac(); hidden.events = back.events
    app = try launch(hidden, visible: ["ek-cal"]); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    hidden.answer(); spin { saved()?.events.isEmpty == true }
    try checks.check("A calendar no longer shown leaves the copy", saved()?.events.isEmpty == true && saved()?.ids.isEmpty == true)
    try app.controller.configure(enabled: true, destination: "ek-cal", visibleIDs: ["ek-cal", "ek-uni"])
    let gone = titles(app.controller.events(in: CalendarRange(start: day, end: end))).isEmpty
    hidden.answer(); spin { titles(app.controller.events(in: CalendarRange(start: day, end: end))) == ["Clase"] }
    try checks.check("…and is read again when he shows it", gone && titles(app.controller.events(in: CalendarRange(start: day, end: end))) == ["Clase"])

    spin { saved()?.events.count == 1 }
    let copy = saved()

    // Something changes, and another month is asked for, while a reading is under way: they wait for the one that has them.
    let busy = SlowMac(); busy.events = [event("Clase", 9)]
    app = try launch(busy); _ = day1(); busy.answer(); spin { !day1().syncing }
    busy.events = [event("Clase", 9), event("Primero", 11)]; busy.onChange(); spin { busy.calls == 2 }
    busy.events.append(event("Segundo", 13)); busy.onChange(); RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    let far = CalendarRange(start: day.addingTimeInterval(200 * 86400), end: day.addingTimeInterval(201 * 86400))
    let unknown = app.controller.events(in: far).status
    busy.answer(); spin { busy.calls == 3 }
    try checks.check("A change and another month asked for during a reading: still said to be under way", unknown == "loading" && day1().syncing)
    busy.answer(); spin { !day1().syncing }
    try checks.check("…and the next reading has both", titles(day1()) == ["Clase", "Primero", "Segundo"] && app.controller.events(in: far).status == "ready" && busy.calls == 3)

    // macOS does not say that something changed: coming back, waking up, «Reintentar» and another time zone ask, and only the last says so.
    let asks: [(String, Bool, () -> Void)] = [("Coming back to the app", false, { app.controller.setForeground(true) }), ("Waking up or «Reintentar»", false, { app.controller.syncNow(force: true) }),
        ("Another time zone", true, { NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil) })]
    for (name, said, ask) in asks {
        let before = busy.calls; busy.events = [event(name, 10)]; ask(); let shown = day1()
        busy.answer(); spin { titles(day1()) == [name] }
        try checks.check("\(name) reads the Mac's calendars again", busy.calls == before + 1 && titles(day1()) == [name] && shown.syncing == said && !day1().syncing)
    }

    // An empty list where there were calendars is asked again before it is believed; without permission it is at once, and the copy goes.
    app = try launch(busy, patience: 1); _ = day1(); busy.answer(); spin { !day1().syncing }
    spin { saved()?.events.count == 1 }
    busy.none = true; busy.onChange(); busy.answer(); RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    try checks.check("An empty list keeps the copy the first time", titles(day1()) == ["Another time zone"] && day1().syncing && saved()?.events.count == 1)
    busy.none = false; busy.answer(); spin { !day1().syncing }
    try checks.check("…and it was nothing", titles(day1()) == ["Another time zone"] && !day1().syncing)
    busy.none = true; busy.onChange(); busy.answer(); RunLoop.current.run(until: Date().addingTimeInterval(0.1)); busy.answer(); spin { saved()?.calendars.isEmpty == true }
    try checks.check("Twice, it is true", saved()?.calendars.isEmpty == true && titles(day1()).isEmpty)
    busy.none = false; busy.onChange(); busy.answer(); spin { app.controller.calendars.contains { $0.id == "ek-uni" } || { _ = day1(); return false }() }
    _ = day1(); busy.answer(); spin { saved()?.events.count == 1 }
    busy.allowed = false; app.controller.setForeground(true); spin { !FileManager.default.fileExists(atPath: file.path) }
    try checks.check("Permission taken away with the app open: coming back takes the events and the copy away", titles(day1()).isEmpty && !FileManager.default.fileExists(atPath: file.path))
    try JSONEncoder().encode(copy).write(to: file)

    // Google's calendar chosen by its id in this Mac, with events, a mark and another one hidden: without permission it goes on the same.
    let names = folder.appendingPathComponent("names.json")
    google.events["g1"] = fromGoogle; google.calendarItems.append(["id": "oculto", "summary": "Oculto", "accessRole": "owner"])
    let revoked = SlowMac(); revoked.events = [event("Clase", 9)]
    app = try launch(revoked, names: names); _ = day1(); revoked.answer(); spin { !day1().syncing && titles(day1()).count == 2 }
    try app.controller.updatePlan(day1().events.first { $0.title == "De Google" }!, kind: "hidden")
    revoked.allowed = false; app.controller.setForeground(true); spin { titles(day1()) == ["De Google"] }
    query = day1()
    try checks.check("Permission taken away: Google's day stays, with its marks, the Mac's leaves, and it says that some are left out",
        titles(query) == ["De Google"] && query.events[0].calendarID == "ek-cal" && app.controller.workKind(query.events[0]) == "hidden" && query.status == "ready" && !query.warning.isEmpty)
    spin { FileManager.default.fileExists(atPath: names.path) }
    app = try launch(revoked, names: names); spin { day1().status != "loading" }
    try checks.check("…and also at the next launch", titles(day1()) == ["De Google"] && day1().status == "ready")
    try app.controller.saveSettings(enabled: true, destination: "ek-cal", visibleIDs: ["ek-cal", "ek-uni", "nadie"])
    try checks.check("Saving without permission lets go of what nobody knows, never of a calendar of the Mac that will be back",
        app.controller.settings.visibleIDs == ["ek-cal", "ek-uni"] && day1().status == "ready" && day1().warning.contains("no están todos") && app.controller.absent(["ek-cal", "ek-uni", "nadie"]) == ["ek-uni"])
    // The account taken away from the Mac and put back: Google's calendar has another id there, and by that one it is hidden.
    let again = SlowMac(); again.cal = "ek-otro"
    app = try launch(again, names: names); _ = day1(); again.answer(); again.answer(); spin { !day1().syncing && day1().status == "ready" }
    func table() -> [String: String]? { try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: names)) }
    spin { table()?["ek-otro"] == "cal" }
    try checks.check("Of two ids of one calendar only the last one names it", table()?["ek-otro"] == "cal" && table()?["ek-cal"] == "" && day1().events.isEmpty)
    again.allowed = false
    app = try launch(again, names: names); spin { day1().status != "loading" && !FileManager.default.fileExists(atPath: file.path) }
    let old = day1()
    app = try launch(again, visible: ["ek-otro"], names: names); spin { day1().status != "loading" }
    try checks.check("…so the hidden one is not seen without permission either, and chosen by its new id it is",
        old.events.isEmpty && old.status == "ready" && titles(day1()) == ["De Google"] && day1().events[0].calendarID == "ek-otro")
    // Nobody ever said which they are: no empty day that looks right, until he chooses again.
    app = try launch(revoked); spin { day1().status != "loading" }
    query = day1()
    try checks.check("Without permission and never known: it asks to choose again, and shows no calendar he did not choose", query.status == "error" && query.events.isEmpty && query.outdated?.contains("Ajustes") == true)
    try app.controller.saveSettings(enabled: true, destination: "cal", visibleIDs: ["ek-cal", "ek-uni", "cal"])
    try checks.check("…and choosing is enough", app.controller.settings.visibleIDs == ["cal"] && titles(day1()) == ["De Google"] && day1().status == "ready" && day1().events[0].calendarID == "cal")
    // The permission is back, and macOS names again what he chose by Google's id.
    revoked.allowed = true; app.controller.setForeground(true); revoked.answer(); spin { day1().error.contains("otro identificador") }
    query = day1()
    // He may have hidden it since, by its new id: that one is not shown for him, and the day is not taken for a whole one.
    try checks.check("Chosen by the id it had: nothing he may have hidden comes back, it asks to choose again, and new blocks go where they did",
        query.status == "error" && query.gap == .unavailable && query.events.isEmpty && app.controller.settings.destination == "ek-cal")
    try app.controller.saveSettings(enabled: true, destination: "cal", visibleIDs: ["cal"])
    try checks.check("…and saved with its row not ticked, it is hidden for good", app.controller.settings.visibleIDs.isEmpty && day1().events.isEmpty && day1().status == "ready" && day1().warning.isEmpty)
    try app.controller.saveSettings(enabled: true, destination: "cal", visibleIDs: ["cal", "ek-cal"])
    try checks.check("…and ticked it is seen, by one id", app.controller.settings.visibleIDs == ["ek-cal"] && titles(day1()) == ["De Google"] && day1().status == "ready" && day1().warning.isEmpty)
    try app.controller.configure(enabled: true, destination: "ek-cal", visibleIDs: ["cal", "ek-cal"])
    try checks.check("One saved by its two ids, as versions before did, is one that is there: the day is a whole one",
        titles(day1()) == ["De Google"] && day1().status == "ready" && day1().warning.isEmpty && day1().gap == nil)
    spin { saved()?.calendars.isEmpty == false }
    google.calendarItems.removeLast()
    // Saved while an account has not loaded: its calendar goes on being chosen.
    let partly = SlowMac(); partly.uni = false; partly.events = [event("Clase", 9)]
    app = try launch(partly); _ = day1(); for _ in 0..<3 { partly.answer() }; spin { _ = day1(); return !app.controller.calendars.isEmpty && !app.controller.calendars.contains { $0.id == "ek-uni" } }
    try app.controller.saveSettings(enabled: true, destination: "ek-cal", visibleIDs: ["ek-cal", "ek-uni"])
    let kept = app.controller.settings.visibleIDs, lacked = day1()
    partly.uni = true; partly.onChange(); for _ in 0..<3 { partly.answer() }; spin { titles(day1()).count == 2 }
    try checks.check("Saving while an account has not loaded keeps its calendar, and it is back by itself", kept == ["ek-cal", "ek-uni"] && !lacked.warning.isEmpty && Set(titles(day1())) == ["Clase", "De Google"] && day1().warning.isEmpty)
    // Two of Google's with one title, and one of them hidden: which one this Mac's id is, nobody knows.
    google.calendarItems.append(["id": "gemelo", "summary": "Deep Work pruebas", "accessRole": "owner"])
    let twins = SlowMac(); twins.events = [event("Clase", 9)]
    app = try launch(twins); _ = day1(); for _ in 0..<3 { twins.answer() }; spin { !day1().syncing && titles(day1()) == ["Clase"] }
    try checks.check("Two calendars of one title are never taken for each other: none is seen in the place of the other, and it is said",
        titles(day1()) == ["Clase"] && !day1().warning.isEmpty && Set(["cal", "gemelo"]).isSubset(of: app.controller.calendars.map(\.id)) && !app.controller.calendars.contains { $0.id == "ek-cal" })
    google.calendarItems.removeLast()
    try JSONEncoder().encode(copy).write(to: file)

    // Never read and silent: Google's day is there, and it says what is not.
    try FileManager.default.removeItem(at: file)
    let never = SlowMac()
    google.calendarItems.append(["id": "oculto", "summary": "Oculto", "accessRole": "owner"])
    app = try launch(never, patience: 0.2); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    seen = app.notices(); spin { app.notices() > seen }
    query = app.controller.events(in: CalendarRange(start: day, end: end))
    // The settings name Google's calendar by its id in this Mac, that nobody has said yet; and he has another of Google's hidden.
    try checks.check("Never read and silent, none of the chosen is known: it says so, with no event of a calendar he did not choose",
        query.status == "error" && query.events.isEmpty && !query.syncing && query.outdated?.contains("no se sabe") == true && app.controller.calendars.contains { $0.id == "oculto" })
    try app.controller.configure(enabled: true, destination: "cal", visibleIDs: ["cal", "ek-uni"])
    query = day1()
    try checks.check("Some known: their events are seen, the hidden one's are not, and the day is not a whole one",
        query.events.map(\.calendarID) == ["cal"] && titles(query) == ["De Google"] && query.status == "error" && query.outdated?.contains("faltan") == true)
    try app.controller.configure(enabled: true, destination: "cal", visibleIDs: ["cal"])
    query = day1()
    try checks.check("All known: nothing is missing, and macOS does not matter", query.events.map(\.calendarID) == ["cal"] && query.status == "ready" && query.outdated == nil)
    try app.controller.configure(enabled: true, destination: "ek-cal", visibleIDs: ["ek-cal", "ek-uni"])
    let before = day1().status; never.answer(); never.answer(); spin { day1().status == "ready" && saved()?.ids == ["ek-uni"] }
    try checks.check("macOS answers at last: a whole day again, by itself", before == "error" && day1().status == "ready" && titles(day1()) == ["De Google"] && day1().outdated == nil && day1().gap == nil)
    google.calendarItems.removeLast()

    // A Mac just turned on, whose keychain does not answer, keeps the copy and shows it; only «no account» takes it away.
    try JSONEncoder().encode(copy).write(to: file)
    credentials.locked = true; forgetCopies(in: folder, access: credentials.read())
    let waking = BackgroundCalendars(file: file) { SlowMac() }
    try checks.check("With the keychain silent at launch the copy stays and is shown", try saved() == copy && waking.calendars().contains { $0.id == "ek-uni" }
        && waking.read(start: day, end: end, calendarIDs: ["ek-uni"]).map(\.title) == ["Clase"])
    credentials.locked = false; forgetCopies(in: folder, access: credentials.read())
    try checks.check("…also with the account there", saved() == copy)
    forgetCopies(in: folder, access: .absent)
    try checks.check("Without an account there is no copy", !FileManager.default.fileExists(atPath: file.path))

    // macOS refuses: as always, Google's calendars go on without the others.
    let refused = SlowMac(); refused.fails = true
    app = try launch(refused); _ = app.controller.events(in: CalendarRange(start: day, end: end))
    seen = app.notices(); refused.answer(); spin { app.notices() > seen }
    try checks.check("With the Mac's calendars out of reach Google's go on", try app.service.calendars().map(\.id) == ["cal"] && !app.service.refreshing)
}
