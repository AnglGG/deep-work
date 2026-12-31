import Foundation
import CalendarDomain
@testable import CalendarAdapter

/// What the stories found, one by one.
func outboxRuleChecks(_ root: URL, _ checks: Checks) throws {
    final class Table {
        let story: OutboxStory, start: Date; var failed: [String] = []
        init(_ root: URL) throws { story = try OutboxStory(0, root.appendingPathComponent("outbox-rules"), calm: true); start = story.day.addingTimeInterval(18 * 3600); story.backend.outbox.haste = 0.6 }
        func note(_ error: Error?) { if let error { failed.append("\(error)") } }
        func create(_ title: String) throws -> CalendarEvent {
            var event = CalendarEvent(calendarID: "cal", title: title, start: CalendarDates.text(start), end: CalendarDates.text(start.addingTimeInterval(3600))); event.url = "deepwork://block/" + title
            let shown = try story.backend.createInBackground(event) { [self] in if case .failure(let error) = $0 { note(error) } }!
            try story.rest(); return shown
        }
        func move(_ event: CalendarEvent, _ hour: Double) throws {
            var fields = event; fields.start = CalendarDates.text(story.day.addingTimeInterval(hour * 3600)); fields.end = CalendarDates.text(story.day.addingTimeInterval(hour * 3600 + 3600))
            story.backend.saveInBackground(fields, replacing: event) { [self] in if case .failure(let error) = $0 { note(error) } }; try story.rest()
        }
        func remove(_ event: CalendarEvent) throws { try story.backend.deleteInBackground(event) { [self] in note($0) }; try story.rest() }
        func net(_ end: OutboxGate.End) throws {
            let before = story.gate.passed; story.gate.open(end); try story.spin("la respuesta") { story.gate.passed > before }
            // Lost, the next thing comes before the queue tries again: with a real network, seconds or minutes.
            if end == .answerLost { try story.waiting() } else { try story.rest() }
        }
        func onScreen(_ title: String) -> CalendarEvent? { story.shown().first { $0.title == title } }
        /// The hours Google has of what goes by that name.
        func there(_ title: String) throws -> [Double] {
            try story.settle()
            return story.google.rawByCal["cal"]!.values.filter { !$0.deleted && $0.json["summary"] as? String == title }.compactMap { (($0.json["start"] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse) }.map { $0.timeIntervalSince(story.day) / 3600 }.sorted()
        }
        deinit { story.gate.close(arrived: false) }
    }
    var t = try Table(root)
    var block = try t.create("Gimnasio"); try t.net(.answerLost); try t.move(block, 20)
    try checks.check("Moved after the answer to its creation was lost: Google has the new hour", try t.there("Gimnasio") == [20] && t.failed.isEmpty)
    t = try Table(root); block = try t.create("Gimnasio"); try t.net(.answerLost); try t.remove(block)
    try checks.check("Removed after the answer to its creation was lost: it does not stay in Google", try t.there("Gimnasio").isEmpty && t.onScreen("Gimnasio") == nil)
    t = try Table(root); try t.move(t.onScreen("Bloque 1")!, 21); try t.net(.answerLost)
    try checks.check("A change whose answer was lost is not somebody else's: no false conflict", try t.there("Bloque 1") == [21] && t.failed.isEmpty)
    t = try Table(root); try t.remove(t.onScreen("Bloque 1")!); try t.net(.answerLost)
    try checks.check("A removal whose answer was lost is done, and the block does not come back", try t.there("Bloque 1").isEmpty && t.failed.isEmpty && t.onScreen("Bloque 1") == nil)
    t = try Table(root); try t.move(t.onScreen("Bloque 0")!, 21); try t.move(t.onScreen("Bloque 1")!, 22); try t.remove(t.onScreen("Bloque 1")!)
    try checks.check("Moved and removed before Google answers: it does not come back to the screen", try t.there("Bloque 1").isEmpty && t.onScreen("Bloque 1") == nil)
    t = try Table(root); block = try t.create("Gimnasio"); try t.net(.fine); try t.remove(block); try t.net(.fine); _ = try t.create("Gimnasio")
    try checks.check("Removed and brought back: Google has it, with an id of its own", try t.there("Gimnasio") == [18] && t.failed.isEmpty)
    t = try Table(root); try t.move(t.onScreen("Bloque 1")!, 21); try t.move(t.onScreen("Bloque 1")!, 22); try t.story.die(); t.failed = []; try t.net(.fine); try t.remove(t.onScreen("Bloque 1")!)
    try checks.check("After opening the app again, a change behind another of its own is no conflict", try t.there("Bloque 1").isEmpty && t.failed.isEmpty)
    t = try Table(root); block = t.onScreen("Bloque 1")!; try t.move(block, 21); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Otro nombre"); try t.story.die(arrived: false)
    try checks.check("Nor does it write over what changed in Google while the app was closed", try t.there("Otro nombre") == [10])
    t = try Table(root); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Otro nombre"); try t.remove(t.onScreen("Bloque 1")!); try t.net(.fine)
    try checks.check("Google refuses to remove what changed there: it is on screen again, with its new name", try t.there("Otro nombre") == [10] && t.failed.count == 1 && t.onScreen("Otro nombre") != nil)
    // Refused with nobody left to answer: the app was closed in between.
    t = try Table(root); block = t.onScreen("Bloque 1")!; try t.move(block, 21); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Otro nombre"); try t.story.die(arrived: false)
    let waiting = t.story.backend.refusals.isEmpty; try t.net(.fine); try t.story.spin("el rechazo") { !t.story.backend.refusals.isEmpty }; let said = t.story.backend.refusals
    try checks.check("Refused after opening the app again: which block, what was asked and why", waiting && said.count == 1 && said[0].change == .change && said[0].before?.title == "Bloque 1"
        && CalendarDates.parse(said[0].event.start) == t.story.day.addingTimeInterval(21 * 3600) && said[0].reason.contains("cambió en Google") && said[0].steps == [""])
    try t.story.die(); t.failed = []; try t.story.spin("el rechazo") { !t.story.backend.refusals.isEmpty }; try t.move(t.onScreen("Otro nombre")!, 22); try t.net(.fine)
    try checks.check("It is still there after closing again, is not sent again and does not hold up what follows", t.story.backend.refusals == said && t.story.backend.outbox.isEmpty && t.failed.isEmpty && (try t.there("Otro nombre")) == [22])
    let folderNow = t.story.root.appendingPathComponent("\(t.story.lives)"); GoogleCalendarOutbox(directory: folderNow).clear()
    try checks.check("Nor does clearing what was left of a sign-out take it away", GoogleCalendarOutbox(directory: folderNow).untold.count == 1)
    t.story.backend.keepRefusal(said[0].id, for: []); try t.story.die()
    try checks.check("Told, it is forgotten for good", t.story.backend.outbox.untold.isEmpty)
    t = try Table(root); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Otro nombre"); try t.move(t.onScreen("Bloque 1")!, 21); try t.net(.fine); let told = t.failed.count, now = t.story.backend.refusals
    now.forEach { t.story.backend.keepRefusal($0.id, for: []) }; try t.story.die()
    try checks.check("With the app open whoever asked is answered, it is kept until it has been read, and it is not said again", told == 1 && now.map(\.live) == [true] && t.story.backend.outbox.untold.isEmpty)
    // Refused without having changed there: Google, asked for what is new, would never say that it is still there.
    t = try Table(root); t.story.google.force412EventID = "ev1"; try t.remove(t.onScreen("Bloque 1")!); try t.story.die(arrived: false)
    t.story.gate.blind = true; try t.net(.fine); try t.story.spin("el rechazo en disco") { !t.story.backend.outbox.untold.isEmpty && !t.story.backend.refreshing }
    let hidden = t.onScreen("Bloque 1") == nil && t.story.backend.refusals.isEmpty
    try t.story.die(arrived: false); try t.story.spin("la relectura") { !t.story.backend.refusals.isEmpty }
    try checks.check("A removal refused after opening the app again is not told until the block is known to be there, also if it is closed meanwhile",
        hidden && t.story.backend.refusals.map(\.change) == [.remove] && t.onScreen("Bloque 1")?.eventID == "ev1" && (try t.there("Bloque 1")) == [10])
    t = try Table(root); t.story.google.force412EventID = "ev1"; try t.remove(t.onScreen("Bloque 1")!); t.story.gate.blind = true; try t.net(.fine); try t.story.spin("la respuesta") { t.failed.count == 1 }
    try checks.check("With the app open it is back at once, before anything is read again", t.onScreen("Bloque 1")?.eventID == "ev1")
    // Taken away with no network and brought back; Google, changed meanwhile, then keeps it.
    for closed in [false, true] {
        t = try Table(root); block = t.onScreen("Bloque 1")!; try t.remove(block); try t.net(.lost); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Bloque 1")
        var back = block; back.eventID = ""; back.seriesID = ""; back.originalStart = ""; var answered: CalendarEvent?
        let copy = try CalendarAsker.$instead.withValue("ev1") { try t.story.backend.createInBackground(back) { answered = try? $0.get() } }!
        try checks.check("Brought back while its removal waits, it is on screen, once\(closed ? ", closed meanwhile" : "")", t.story.shown().filter { $0.title == "Bloque 1" }.map(\.eventID) == [copy.eventID])
        if closed { try t.story.die(arrived: false) } else { try t.story.rest() }
        try checks.check("…and Google, that kept it, has only that one", try t.there("Bloque 1") == [10] && t.onScreen("Bloque 1")?.eventID == "ev1" && t.story.shown().filter { $0.title == "Bloque 1" }.count == 1)
        if !closed { try checks.check("…which is the one that answers", answered?.eventID == "ev1") }
    }
    // What was changed in it since is only in the copy.
    t = try Table(root); block = t.onScreen("Bloque 1")!; try t.remove(block); try t.net(.lost); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Bloque 1")
    block.eventID = ""; block.seriesID = ""; block.originalStart = ""; block = try CalendarAsker.$instead.withValue("ev1") { try t.story.backend.createInBackground(block) { _ in } }!
    try t.move(block, 20)
    try checks.check("Moved after bringing it back, that is not lost", try t.there("Bloque 1") == [10, 20])
    /// «Deshacer» of a removal.
    func bring(_ event: CalendarEvent, _ id: String) throws -> CalendarEvent {
        var back = event; back.eventID = ""; back.seriesID = ""; back.originalStart = ""
        return try CalendarAsker.$instead.withValue(id) { try t.story.backend.createInBackground(back) { [t] in if case .failure(let error) = $0 { t.note(error) } } }!
    }
    // The same with what is not seen in the day, and with the app closed behind the change.
    for closed in [false, true] {
        t = try Table(root); block = t.onScreen("Bloque 1")!; try t.remove(block); try t.net(.lost); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Bloque 1")
        block = try bring(block, "ev1"); if closed { try t.story.die(arrived: false); block = t.onScreen("Bloque 1")! }
        var noted = block; noted.reminderMinutes = 15; t.story.backend.saveInBackground(noted, replacing: block) { [t] in if case .failure(let error) = $0 { t.note(error) } }; try t.story.rest()
        let hours = try t.there("Bloque 1"), kept = t.story.google.rawByCal["cal"]![block.eventID]
        try checks.check("Nor a reminder put in it\(closed ? ", closed in between" : "")", hours == [10, 10] && kept?.deleted == false && t.story.shown().contains { $0.eventID == block.eventID && $0.reminderMinutes == 15 })
    }
    // Moved, taken away and brought back behind another change: the hour it had is only in the copy.
    t = try Table(root); try t.move(t.onScreen("Bloque 0")!, 8); try t.move(t.onScreen("Bloque 1")!, 21); block = t.onScreen("Bloque 1")!; try t.remove(block)
    t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Bloque 1"); _ = try bring(block, "ev1")
    try checks.check("Nor the hour it had been moved to", try t.there("Bloque 1") == [10, 21])
    // Twice.
    t = try Table(root); block = t.onScreen("Bloque 1")!; try t.remove(block); try t.net(.lost); t.story.google.externalEdit(calID: "cal", eventID: "ev1", summary: "Bloque 1")
    let once = try bring(block, "ev1"); try t.remove(once); _ = try bring(once, once.eventID)
    try checks.check("Taken away and brought back twice, it is one", try t.there("Bloque 1") == [10] && t.onScreen("Bloque 1")?.eventID == "ev1" && t.story.shown().filter { $0.title == "Bloque 1" }.count == 1)
    t = try Table(root); block = t.onScreen("Bloque 1")!; try t.remove(block); try t.net(.lost)
    block.eventID = ""; block.seriesID = ""; block.originalStart = ""; _ = try CalendarAsker.$instead.withValue("ev1") { try t.story.backend.createInBackground(block) { _ in } }
    try checks.check("Removed there after all, it is brought back", try t.there("Bloque 1") == [10] && t.onScreen("Bloque 1").map { $0.eventID != "ev1" } == true)
    let folder = root.appendingPathComponent("outbox-damaged"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("[{".utf8).write(to: folder.appendingPathComponent("google-calendar-outbox.json")); let queue = GoogleCalendarOutbox(directory: folder)
    try checks.check("A queue that cannot be read is set aside, not lost, and it is said", try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("ilegible") } && queue.problem?.contains("no se han podido leer") == true)
    let shut = root.appendingPathComponent("outbox-shut"), inside = shut.appendingPathComponent("google-calendar-outbox.json"); try FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true)
    try Data("[]".utf8).write(to: inside); try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inside.path); let closed = GoogleCalendarOutbox(directory: shut)
    try checks.check("Nor one that is there and cannot be opened", closed.problem != nil && (try FileManager.default.contentsOfDirectory(atPath: shut.path).contains { $0.contains("ilegible") }))
    // Who keeps the reports has to be able to read them all.
    for name in try FileManager.default.contentsOfDirectory(atPath: shut.path) { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shut.appendingPathComponent(name).path) }
    let full = root.appendingPathComponent("outbox-full"); try FileManager.default.createDirectory(at: full, withIntermediateDirectories: true)
    let stuck = GoogleCalendarOutbox(directory: full), clean = stuck.problem == nil
    func add(_ id: String) { stuck.enqueue(GoogleOutboxOp(opID: id, kind: .patch, calendarID: "cal", eventID: id, generation: 0, event: CalendarEvent(eventID: id, calendarID: "cal", title: id, start: "", end: ""), createdAt: Date())) }
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: full.path); add("uno"); let why = stuck.problem
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: full.path); add("dos")
    try checks.check("A queue that cannot be written says so while it lasts", clean && why?.contains("no se puede guardar") == true && stuck.problem == nil && GoogleCalendarOutbox(directory: full).snapshotAll().count == 2)
}
