import Foundation
import CalendarDomain
@testable import CalendarAdapter

/// SplitMix64: the same seed is the same story.
struct OutboxDice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed); state = next() ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ n: Int) -> Int { Int.random(in: 0..<n, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { roll(100) < percent }
}
private func need(_ ok: Bool, _ what: @autoclosure () -> String) throws { if !ok { throw NSError(domain: what(), code: 1) } }

/// Google one write at a time: each waits at the gate until the story says how it ends, so a seed is always the same story.
final class OutboxGate: GoogleTransport {
    enum End { case fine, lost, answerLost, busy }
    let google: SyncTokenGoogleDouble
    private let turn = NSCondition()
    private var waiting: URLRequest?, end: End?, closed = false
    /// Nothing can be read, though what is written gets there.
    var blind = false
    private(set) var passed = 0
    init(_ google: SyncTokenGoogleDouble) { self.google = google }
    var knocking: Bool { turn.lock(); defer { turn.unlock() }; return waiting != nil }
    func open(_ end: End) { turn.lock(); self.end = end; turn.broadcast(); turn.unlock() }
    /// The app died: what was at the gate got there or not, and nothing else leaves.
    func close(arrived: Bool) { turn.lock(); let last = waiting; closed = true; turn.broadcast(); turn.unlock(); if arrived, let last { _ = try? google.send(last) } }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        guard request.url?.host != "oauth2.googleapis.com", request.httpMethod != "GET" else {
            turn.lock(); defer { turn.unlock() }; if closed { throw CalendarFailure.invalid("muerta") }
            if blind, request.url?.path.hasSuffix("/events") == true { throw CalendarFailure.unavailable("sin red") }
            return try google.send(request)
        }
        turn.lock()
        guard !closed else { turn.unlock(); throw CalendarFailure.invalid("muerta") }
        waiting = request
        while end == nil && !closed { turn.wait() }
        let how = end; end = nil; waiting = nil; passed += 1; let dead = closed
        turn.unlock()
        if dead { throw CalendarFailure.invalid("muerta") }
        switch how! {
        case .fine: return try google.send(request)
        case .lost: throw CalendarFailure.unavailable("sin red")
        case .answerLost: _ = try google.send(request); throw CalendarFailure.unavailable("respuesta perdida")
        case .busy: return GoogleResponse(status: 503, body: Data("{}".utf8), retryAfter: 0.001)
        }
    }
}

/// The calendar's own changes through its queue on disk, with the network, the answers and the app failing at any moment.
final class OutboxStory {
    var dice: OutboxDice, google = SyncTokenGoogleDouble(), gate: OutboxGate, backend: GoogleCalendarBackend, lives = 0, serial = 0, log: [String] = [], stats: [String: Int] = [:]
    let root: URL, day: Date, calm: Bool
    /// What the screen said last of each block: nil, removed.
    var wanted: [String: CalendarEvent?] = [:], binned: [CalendarEvent] = []
    /// Said to have failed, and touched in Google itself.
    var refused: [String: String] = [:], elsewhere = Set<String>()
    init(_ seed: Int, _ root: URL, calm: Bool) throws {
        dice = OutboxDice(seed); self.calm = calm; self.root = root.appendingPathComponent("life-" + UUID().uuidString)
        // A folder of its own: a dead app of the story before still finishes its last request, and it would empty this one's queue.
        // An ordinary day, and the nights Spain changes the clock.
        day = CalendarDates.parse(["2026-12-21T00:00:00+01:00", "2027-03-28T00:00:00+01:00", "2027-10-31T00:00:00+02:00"][seed % 3])!
        for n in 0..<3 { google.rawByCal["cal"]!["ev\(n)"] = .init(id: "ev\(n)", json: ["id": "ev\(n)", "etag": "\"v\(n)\"", "status": "confirmed", "summary": "Bloque \(n)", "organizer": ["self": true], "start": ["dateTime": CalendarDates.text(day.addingTimeInterval(Double(9 + n) * 3600))], "end": ["dateTime": CalendarDates.text(day.addingTimeInterval(Double(10 + n) * 3600))]], revision: n, deleted: false, isMaster: false, seriesID: nil) }
        google.globalRev = 3
        gate = OutboxGate(google); backend = Self.life(gate, self.root.appendingPathComponent("0"), day)
        try wake()
        for event in shown() { wanted[event.eventID] = event }
    }
    static func life(_ gate: OutboxGate, _ folder: URL, _ day: Date) -> GoogleCalendarBackend {
        let backend = GoogleCalendarBackend(session: GoogleSession(store: MemoryCredentials(), transport: gate), clock: Date.init, outboxDirectory: folder)
        backend.loadsInBackground = true; backend.restore(from: GoogleCalendarCache(directory: folder)); backend.outbox.haste = 0.03
        return backend
    }
    func note(_ what: String) { log.append(what) }
    func shown() -> [CalendarEvent] { ((try? backend.read(start: day, end: day.addingTimeInterval(3 * 86400), calendarIDs: ["cal"])) ?? []).sorted { $0.eventID < $1.eventID } }
    func spin(_ what: String, until done: () -> Bool) throws {
        let limit = Date().addingTimeInterval(5)
        while !done() { guard Date() < limit else { throw NSError(domain: "se queda esperando: \(what)\n\(log.suffix(12).joined(separator: "\n"))", code: 1) }; RunLoop.main.run(until: Date().addingTimeInterval(0.0005)) }
    }
    /// The queue at rest: empty, or with a request at the gate.
    func rest() throws { try spin("la cola") { gate.knocking || backend.outbox.isEmpty }; RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
    /// The change whose answer did not come is in the queue again, before its next try.
    func waiting() throws { try spin("el reintento") { gate.knocking || backend.outbox.snapshotAll().contains { $0.attempts > 0 && $0.nextRetryAt != nil } } }
    func wake() throws { _ = try? backend.calendars(); try spin("la lista") { (try? backend.calendars()) != nil }; _ = shown(); try spin("los días") { _ = shown(); return !backend.refreshing }; try rest() }
    /// Killed, and opened again over what was on disk.
    func die(arrived: Bool? = nil) throws {
        backend.cache?.flush(); lives += 1
        let old = root.appendingPathComponent("\(lives - 1)"), new = root.appendingPathComponent("\(lives)"), arrived = arrived ?? dice.chance(50)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true); try FileManager.default.copyItem(at: old, to: new)
        gate.close(arrived: arrived); note("muere, la petición \(arrived ? "llegó" : "no llegó")"); stats["muertes", default: 0] += 1
        gate = OutboxGate(google); backend = Self.life(gate, new, day); try wake()
    }
    func answer(_ id: String, _ text: String) -> (Error?) -> Void { { [weak self, lives] error in if let error, self?.lives == lives { self?.refused[id] = "\(text): \(error)"; self?.note("no se pudo: \(text) \(error)") } } }
    func step() throws {
        serial += 1
        let mine = shown().randomElement(using: &dice), start = day.addingTimeInterval(Double(dice.roll(120)) * 900)
        switch dice.roll(12) {
        case 0, 1:
            var event = CalendarEvent(calendarID: "cal", title: "Nuevo \(serial)", start: CalendarDates.text(start), end: CalendarDates.text(start.addingTimeInterval(3600)))
            event.url = "deepwork://block/\(serial)"
            // «Deshacer» of having removed one: the same again.
            if calm, dice.chance(40), let last = binned.popLast() { event.title = last.title; event.start = last.start; event.end = last.end; event.url = last.url }
            var made = ""; let title = "crear \(event.title)"
            let shown = try backend.createInBackground(event) { [weak self, lives] in if case .failure(let error) = $0, let self, self.lives == lives { answer(made, title)(error) } }!
            made = shown.eventID; wanted[made] = shown; note("\(title) \(made.prefix(5)) \(event.start)")
        case 2, 3, 4, 5:
            guard let mine else { return }
            var fields = mine; fields.start = CalendarDates.text(start); fields.end = CalendarDates.text(start.addingTimeInterval(3600)); if dice.chance(40) { fields.title = "Nombre \(serial)" }
            note("cambiar \(mine.title) \(mine.eventID.prefix(5)) → \(fields.title) \(fields.start)"); wanted[mine.eventID] = fields
            let told = answer(mine.eventID, "cambiar \(fields.title)")
            backend.saveInBackground(fields, replacing: mine) { if case .failure(let error) = $0 { told(error) } }
        case 6: guard let mine else { return }; note("quitar \(mine.title) \(mine.eventID.prefix(5))"); wanted[mine.eventID] = .some(nil); binned.append(mine); try backend.deleteInBackground(mine, completion: answer(mine.eventID, "quitar \(mine.title)"))
        case 7, 8, 9:
            guard gate.knocking else { return }
            let end: OutboxGate.End = [.fine, .fine, .lost, .answerLost, .busy][dice.roll(5)], before = gate.passed
            note("la red: \(end)"); gate.open(end); try spin("la respuesta") { gate.passed > before }; stats["\(end)", default: 0] += 1
            // Ángel does something else before the queue tries again.
            if end == .lost || end == .answerLost, dice.chance(60) { try waiting(); try step() }
        case 10: if dice.chance(40) { try die() }
        default:
            guard !calm, let id = google.rawByCal["cal"]!.filter({ !$0.value.deleted }).keys.sorted().randomElement(using: &dice) else { return }
            note("en Google: \(id.prefix(5)) → Google \(serial)"); elsewhere.insert(id); google.externalEdit(calID: "cal", eventID: id, summary: "Google \(serial)")
            backend.syncNow(force: true); try spin("el repaso") { !backend.refreshing }
        }
        try rest()
    }
    func settle() throws {
        while !backend.outbox.isEmpty { try rest(); if gate.knocking { let before = gate.passed; gate.open(.fine); try spin("la respuesta") { gate.passed > before } } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        // One whole reading asked for once all is written, and no more: asked for with another on its way, it would not be made.
        try spin("el repaso de antes") { !backend.polling && !backend.refreshing }
        backend.syncNow(force: true); try spin("el repaso") { !backend.polling && !backend.refreshing }
    }
    func verify() throws {
        let tale = log.suffix(20).joined(separator: "\n"), there = google.rawByCal["cal"]!.filter { !$0.value.deleted }
        func text(_ id: String) -> String { there[id].map { "\($0.json["summary"] ?? "") \((($0.json["start"] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse)?.timeIntervalSince1970 ?? 0)" } ?? "nada" }
        func text(_ event: CalendarEvent?) -> String { event.map { "\($0.title) \(CalendarDates.parse($0.start)!.timeIntervalSince1970)" } ?? "nada" }
        let screen = Dictionary(shown().map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        for id in Set(there.keys).union(screen.keys) { try need(text(id) == text(screen[id]), "la pantalla dice \(text(screen[id])) y Google \(text(id)) (\(id.prefix(5)))\n\(tale)") }
        for (id, event) in wanted {
            if elsewhere.contains(id) || !calm && refused[id] != nil { continue }
            try need(refused[id] == nil, "solo, nada se rechaza: \(refused[id]!)\n\(tale)")
            try need(text(id) == text(event), "quería \(text(event)) y Google tiene \(text(id)) (\(id.prefix(5)))\n\(tale)")
        }
        let titles = there.values.map { "\($0.json["summary"] ?? "")" }
        try need(Set(titles).count == titles.count, "dos veces lo mismo: \(titles.sorted())\n\(tale)")
        for id in there.keys { try need(wanted[id] != nil, "\(text(id)) no lo creó nadie\n\(tale)") }
    }
}

func outboxStoryChecks(_ root: URL, _ checks: Checks, calm kinds: [Bool] = [true, false]) throws {
    let environment = ProcessInfo.processInfo.environment, seeds = environment["SYNC_SEEDS"].flatMap(Int.init) ?? 40, from = environment["SYNC_FROM"].flatMap(Int.init) ?? 0
    for calm in kinds {
        var failures: [String] = [], stats: [String: Int] = [:]
        for seed in from..<from + seeds { advanced("historia \(seed)")
            do {
                let story = try OutboxStory(seed, root.appendingPathComponent(calm ? "outbox-stories" : "outbox-stories-google"), calm: calm)
                defer { story.gate.close(arrived: false) }
                for _ in 0..<35 { try story.step() }
                try story.settle(); try story.verify(); stats.merge(story.stats, uniquingKeysWith: +)
            } catch { failures.append("semilla \(seed) \(calm ? "solo" : "con Google"): \((error as NSError).domain)") }
            if failures.count > 3 { break }
        }
        if !failures.isEmpty { fputs(failures.map { String($0.prefix(2200)) }.joined(separator: "\n\n") + "\n", stderr) }
        print("outbox stories", calm, stats)
        try checks.check(calm ? "\(seeds) stories of blocks changed with Google, its answers and the app failing: Google ends as the screen said" : "\(seeds) stories with changes in Google itself too: what is not there is said, nothing twice", failures.isEmpty)
    }
}

/// Google answers a reading late: with what there was when it was asked or, `fresh`, with what there is by then.
/// `full`: the one of the whole calendar; if not, the one of what changed.
private final class LateReadings: GoogleTransport {
    let google: SyncTokenGoogleDouble
    private let turn = NSCondition()
    private var holding: Bool?, held = 0
    let fresh: Bool
    init(_ google: SyncTokenGoogleDouble, fresh: Bool) { self.google = google; self.fresh = fresh }
    var waiting: Bool { turn.lock(); defer { turn.unlock() }; return held > 0 }
    func hold(full: Bool?) { turn.lock(); holding = full; turn.broadcast(); turn.unlock() }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        turn.lock(); defer { turn.unlock() }
        guard request.httpMethod ?? "GET" == "GET", let url = request.url, url.path.hasSuffix("/events") else { return try google.send(request) }
        let full = !(url.query ?? "").contains("syncToken=")
        func wait() { if holding == full { held += 1; while holding == full { turn.wait() }; held -= 1 } }
        if fresh { wait() }
        let answer = Result { try google.send(request) }
        if !fresh { wait() }
        return try answer.get()
    }
}
/// What is done while a reading is on its way stays on the screen when it arrives, and the next one finds nothing amiss.
func lateReadingChecks(_ root: URL, _ checks: Checks) throws {
    for (full, fresh) in [(false, false), (false, true), (true, false), (true, true)] {
        let google = SyncTokenGoogleDouble(), late = LateReadings(google, fresh: fresh), day = CalendarDates.parse("2026-12-21T00:00:00+01:00")!
        let reading = (full ? "the whole calendar" : "what changed") + (fresh ? ", answered after," : "")
        func hour(_ h: Double) -> String { CalendarDates.text(day.addingTimeInterval(h * 3600)) }
        for (n, id) in ["mueve", "estira", "nombre", "quita", "vuelve", "fuera"].enumerated() {
            google.rawByCal["cal"]![id] = .init(id: id, json: ["id": id, "etag": "\"v\(n)\"", "status": "confirmed", "summary": id, "organizer": ["self": true], "start": ["dateTime": hour(Double(8 + n))], "end": ["dateTime": hour(Double(9 + n))]], revision: n + 1, deleted: false, isMaster: false, seriesID: nil)
        }
        google.rawByCal["cal"]!["serie"] = .init(id: "serie", json: ["id": "serie", "etag": "\"v6\"", "status": "confirmed", "summary": "serie", "organizer": ["self": true], "recurrence": ["RRULE:FREQ=DAILY;COUNT=3"],
            "start": ["dateTime": hour(22), "timeZone": "Europe/Madrid"], "end": ["dateTime": hour(23), "timeZone": "Europe/Madrid"]], revision: 7, deleted: false, isMaster: true, seriesID: nil)
        google.globalRev = 7
        let backend = GoogleCalendarBackend(session: GoogleSession(store: MemoryCredentials(), transport: late), clock: Date.init, outboxDirectory: root.appendingPathComponent("late-reading-\(full)-\(fresh)"))
        backend.loadsInBackground = true; backend.outbox.haste = 0.03
        func events() -> [CalendarEvent] { (try? backend.read(start: day, end: day.addingTimeInterval(86400), calendarIDs: ["cal"])) ?? [] }
        func text(_ event: CalendarEvent) -> String { let at = [event.start, event.end].map { (CalendarDates.parse($0)?.timeIntervalSince(day) ?? -1) / 3600 }; return "\(event.title) \(at[0])-\(at[1])" }
        func screen() -> [String] { events().map(text).sorted() }
        func spin(_ done: () -> Bool) { let limit = Date().addingTimeInterval(10); while !done(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) } }
        spin { (try? backend.calendars()) != nil }; spin { events().count == 7 && !backend.refreshing }
        // It brings something: one that finds nothing new leaves the copy as it is. Its token forgotten by Google, it has to read everything again.
        google.externalEdit(calID: "cal", eventID: "fuera", summary: "de fuera")
        if full { google.invalidateTokens() }
        late.hold(full: full); backend.syncNow(force: true); spin { late.waiting }
        var answers = 0, asked = 0, failed: [String] = []
        func done(_ error: Error?) { answers += 1; if let error { failed.append("\(error)") } }
        func edit(_ title: String, _ change: (inout CalendarEvent) -> Void) {
            guard let old = events().first(where: { $0.title == title }) else { failed.append("no \(title)"); return }
            var new = old; change(&new); asked += 1
            backend.saveInBackground(new, replacing: old) { if case let .failure(error) = $0 { done(error) } else { done(nil) } }
        }
        func make(_ title: String) throws {
            var new = CalendarEvent(calendarID: "cal", title: title, start: hour(15), end: hour(16)); new.url = "deepwork://block/" + title; asked += 1
            _ = try backend.createInBackground(new) { if case let .failure(error) = $0 { done(error) } else { done(nil) } }
        }
        func remove(_ title: String) throws { asked += 1; try backend.deleteInBackground(events().first { $0.title == title }!, completion: done) }
        try make("nuevo"); try make("ida"); try make("fantasma")
        edit("mueve") { $0.start = hour(17); $0.end = hour(18) }
        edit("estira") { $0.end = hour(9.75) }
        edit("nombre") { $0.title = "otro nombre" }
        edit("vuelve") { $0.start = hour(20); $0.end = hour(21) }
        try remove("quita"); try remove("serie")
        spin { answers == asked && backend.outbox.isEmpty }
        // Taken back, one after Google had it.
        edit("vuelve") { $0.start = hour(12); $0.end = hour(13) }; try remove("ida")
        spin { answers == asked && backend.outbox.isEmpty }
        // Made here and removed there: this reading may not know which came last, the next one does.
        google.externalDelete(calID: "cal", title: "fantasma")
        let right = ["de fuera 13.0-14.0", "estira 9.0-9.75", "mueve 17.0-18.0", "nuevo 15.0-16.0", "otro nombre 10.0-11.0", "vuelve 12.0-13.0"]
        // Until it arrives, what came from outside is not known.
        let ghost = "fantasma 15.0-16.0", before = screen(), early = (right.map { $0.replacingOccurrences(of: "de fuera", with: "fuera") } + [ghost]).sorted()
        late.hold(full: nil); spin { screen().contains("de fuera 13.0-14.0") }
        let after = screen(), calls = google.snapshotCalls().count
        try checks.check("A reading of \(reading) that began before does not take back what was made, moved, stretched, renamed, removed or undone meanwhile (\(before == early ? "" : "before: \(before); ")\(after); \(failed))",
                         failed.isEmpty && before == early && after.filter { $0 != ghost } == right)
        google.externalEdit(calID: "cal", eventID: "fuera", summary: "cambiado")
        let next = right.map { $0.replacingOccurrences(of: "de fuera", with: "cambiado") }.sorted()
        spin { backend.syncNow(force: true); return screen() == next }
        let whole = google.snapshotCalls()[calls...].filter { $0.method == "GET" && $0.path.hasSuffix("/events") && $0.status == 200 && !$0.query.contains("syncToken=") }.count
        try checks.check("…reading everything once more at most (\(whole))", whole <= (full ? 1 : 0))
        try checks.check("…and the next one of \(reading) goes on from there, without the one removed there (\(screen()))", screen() == next)
    }
}

/// Two readings at once and a block made meanwhile: each waits at its door until the check opens it.
private final class CrossedReadings: GoogleTransport {
    /// `first`: the reading from before the block; `second`: the one that brings it; `answer`: Google's to the block, that is already there.
    enum Door { case first, second, answer }
    let google: SyncTokenGoogleDouble, fresh: Bool
    private let turn = NSCondition()
    private var armed = false, readings = 0, waiting = Set<Door>(), opened = Set<Door>()
    init(_ google: SyncTokenGoogleDouble, fresh: Bool) { self.google = google; self.fresh = fresh }
    func arm() { turn.lock(); armed = true; turn.unlock() }
    func waits(_ door: Door) -> Bool { turn.lock(); defer { turn.unlock() }; return waiting.contains(door) }
    func open(_ door: Door) { turn.lock(); opened.insert(door); turn.broadcast(); turn.unlock() }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        turn.lock(); defer { turn.unlock() }
        func wait(_ door: Door) { waiting.insert(door); while !opened.contains(door) { turn.wait() }; waiting.remove(door) }
        guard armed, request.url?.path.hasSuffix("/events") == true else { return try google.send(request) }
        guard request.httpMethod ?? "GET" == "GET" else {
            let answer = try google.send(request)
            if !String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("RRULE") { wait(.answer) }
            return answer
        }
        readings += 1
        if readings == 2 || readings == 1 && fresh { wait(readings == 1 ? .first : .second); return try google.send(request) }
        let late = readings == 1, answer = Result { try google.send(request) }
        if late { wait(.first) }
        return try answer.get()
    }
}
/// A block that another reading brought before its own answer came stays when an older one arrives without it; removed in Google, it goes.
func crossedReadingChecks(_ root: URL, _ checks: Checks) throws {
    for removed in [false, true] {
        let google = SyncTokenGoogleDouble(), crossed = CrossedReadings(google, fresh: removed), day = CalendarDates.parse("2026-12-21T00:00:00+01:00")!
        func hour(_ h: Double) -> String { CalendarDates.text(day.addingTimeInterval(h * 3600)) }
        google.rawByCal["cal"]!["fuera"] = .init(id: "fuera", json: ["id": "fuera", "etag": "\"v1\"", "status": "confirmed", "summary": "fuera", "organizer": ["self": true], "start": ["dateTime": hour(8)], "end": ["dateTime": hour(9)]], revision: 1, deleted: false, isMaster: false, seriesID: nil)
        google.globalRev = 1
        let backend = GoogleCalendarBackend(session: GoogleSession(store: MemoryCredentials(), transport: crossed), clock: Date.init, outboxDirectory: root.appendingPathComponent("crossed-reading-\(removed)"))
        backend.loadsInBackground = true; backend.outbox.haste = 0.03
        func titles() -> [String] { ((try? backend.read(start: day, end: day.addingTimeInterval(86400), calendarIDs: ["cal"])) ?? []).map(\.title).sorted() }
        func spin(_ done: () -> Bool) { let limit = Date().addingTimeInterval(10); while !done(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) } }
        spin { (try? backend.calendars()) != nil }; spin { titles() == ["fuera"] && !backend.refreshing }
        google.externalEdit(calID: "cal", eventID: "fuera", summary: "de fuera")
        crossed.arm(); backend.syncNow(force: true); spin { crossed.waits(.first) }
        var answers = 0, failed: [String] = []
        func make(_ title: String, _ start: Double, _ rule: [String] = []) throws -> String {
            var new = CalendarEvent(calendarID: "cal", title: title, start: hour(start), end: hour(start + 1)); new.recurrence = rule
            return try backend.createInBackground(new) { answers += 1; if case let .failure(error) = $0 { failed.append("\(error)") } }!.eventID
        }
        // A new series asks for a reading of its own, though the other is still on its way.
        _ = try make("serie", 22, ["RRULE:FREQ=DAILY;COUNT=2"]); let id = try make("nuevo", 15)
        spin { crossed.waits(.second) && crossed.waits(.answer) }
        crossed.open(.second); spin { backend.rawByCalendar["cal"]?[id] != nil }
        let brought = backend.rawByCalendar["cal"]?[id] != nil && answers == 1
        crossed.open(.answer); spin { answers == 2 && backend.outbox.isEmpty }
        if removed { google.externalDelete(calID: "cal", title: "nuevo") }
        crossed.open(.first); spin { !backend.polling }
        let after = titles()
        try checks.check(removed ? "A block removed in Google goes with the reading that says so, though it began before it was made (\(after); \(failed))"
                                 : "A block already brought by another reading stays when an older one comes without it (\(after); \(failed))",
                         brought && failed.isEmpty && after == (removed ? ["de fuera", "serie"] : ["de fuera", "nuevo", "serie"]))
        if !removed {
            google.externalDelete(calID: "cal", title: "nuevo")
            backend.syncNow(force: true); spin { !backend.polling }
            try checks.check("…and removed there afterwards, the next one takes it away (\(titles()))", titles() == ["de fuera", "serie"])
        }
    }
}

/// The copy on disk of a version that did not read the rooms is shown as it is and read whole once.
func roomCacheChecks(_ root: URL, _ checks: Checks) throws {
    let folder = root.appendingPathComponent("room-cache"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let cache = GoogleCalendarCache(directory: folder)
    var snapshot = GoogleCalendarCache.Snapshot(account: "yo", calendars: nil, windows: [:], etags: ["a": "1"], reminders: [:]); snapshot.syncTokens = ["cal": "t"]
    cache.save { snapshot }; cache.flush()
    try checks.check("A copy with the rooms read goes on asking only for changes", cache.load(account: "yo")?.syncTokens == ["cal": "t"])
    cache.flush()
    let text = try String(contentsOf: cache.file, encoding: .utf8), old = text.replacingOccurrences(of: "\"rooms\":true,", with: "").replacingOccurrences(of: ",\"rooms\":true", with: "")
    try Data(old.utf8).write(to: cache.file)
    let read = GoogleCalendarCache(directory: folder).load(account: "yo")
    try checks.check("One from before is kept and read whole", old != text && read?.syncTokens == [:] && read?.etags == ["a": "1"])
}

/// «Este y los siguientes» is three writes (the new series, the end of the old one, its room). Whatever happens at each, and also with the
/// app closed there, one new series is left and the old one ends.
func seriesOnceChecks(_ root: URL, _ checks: Checks) throws {
    enum Trouble { case dies(arrived: Bool), network(OutboxGate.End) }
    let end = ["RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=20261221T225959Z"]
    func cut(_ rule: String, allDay: Bool = false) -> Bool { GoogleCalendarBackend.ends(["EXDATE:20261214", rule], as: end, allDay: allDay) }
    try checks.check("A series is cut when it ends there, in whatever order Google writes it",
        cut("RRULE:FREQ=WEEKLY;UNTIL=20261221T225959Z;BYDAY=MO") && cut("RRULE:FREQ=WEEKLY;UNTIL=20261221;BYDAY=MO", allDay: true) && !cut("RRULE:FREQ=WEEKLY;UNTIL=20261221T235959Z;BYDAY=MO") && !cut("RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=4"))
    var wrong: [String] = [], told = 0
    for rule in ["RRULE:FREQ=DAILY;COUNT=10", "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE"] { for step in 0..<3 {
        for (name, trouble) in [("se cierra, sin llegar", Trouble.dies(arrived: false)), ("se cierra, llegada", .dies(arrived: true)), ("sin red", .network(.lost)), ("respuesta perdida", .network(.answerLost)), ("ocupado", .network(.busy))] {
            let story = try OutboxStory(0, root.appendingPathComponent("series-once"), calm: true), google = story.google
            google.ordersRules = true
            let start = story.day.addingTimeInterval(20 * 3600), room: [String: Any] = ["email": "sala@resource.calendar.google.com", "resource": true]
            google.globalRev += 1
            google.rawByCal["cal"]!["ser"] = .init(id: "ser", json: ["id": "ser", "etag": "\"v\(google.globalRev)\"", "status": "confirmed", "summary": "Serie", "organizer": ["self": true],
                "start": ["dateTime": CalendarDates.text(start), "timeZone": "Europe/Madrid"], "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600)), "timeZone": "Europe/Madrid"],
                "recurrence": [rule], "attendees": [room]], revision: google.globalRev, deleted: false, isMaster: true, seriesID: nil)
            story.backend.syncNow(force: true)
            try story.spin("la serie") { story.shown().filter { $0.title == "Serie" }.count > 1 }
            let second = story.shown().filter { $0.title == "Serie" }.sorted { $0.start < $1.start }[1]
            var fields = second; fields.title = "Desde mañana"
            _ = try story.backend.saveSeriesInBackground(fields, occurrence: second, scope: .following) { _ in told += 1 }
            func pass(_ end: OutboxGate.End) throws { try story.rest(); let before = story.gate.passed; story.gate.open(end); try story.spin("la respuesta") { story.gate.passed > before } }
            for _ in 0..<step { try pass(.fine) }
            switch trouble {
            case let .dies(arrived): try story.rest(); try story.die(arrived: arrived)
            case let .network(end): try pass(end)
            }
            // Cut already, and touched there since (a guest answers): asked to cut it again, Google would say no.
            if let there = google.rawByCal["cal"]!["ser"]?.json["recurrence"] as? [String], there[0].contains("UNTIL=") { google.force412EventID = "ser" }
            try story.settle()
            let live = google.rawByCal["cal"]!.values.filter { !$0.deleted }, new = live.filter { $0.json["summary"] as? String == "Desde mañana" }
            let old = (google.rawByCal["cal"]!["ser"]?.json["recurrence"] as? [String])?.first ?? ""
            func rooms(_ entry: SyncTokenGoogleDouble.Entry?) -> Int { (entry?.json["attendees"] as? [[String: Any]])?.filter { $0["resource"] as? Bool == true }.count ?? 0 }
            if new.count != 1 || !old.contains("UNTIL=") || rooms(new.first) != 1 || rooms(google.rawByCal["cal"]!["ser"]) != 1 || live.count != 5 {
                wrong.append("\(rule), paso \(step), \(name): \(new.count) series nuevas, vieja \(old), salas \(rooms(new.first)), \(live.count) eventos")
            }
        }
    } }
    try checks.check("A series ends before a day, or not, however its end is written", GoogleCalendarBackend.over(["RRULE:FREQ=DAILY;UNTIL=20261222T185959Z"], by: CalendarDates.parse("2026-12-23T20:00:00+01:00")!)
        && !GoogleCalendarBackend.over(["RRULE:FREQ=DAILY;UNTIL=20261223T185959Z"], by: CalendarDates.parse("2026-12-23T19:30:00+01:00")!) && !GoogleCalendarBackend.over(["RRULE:FREQ=DAILY;UNTIL=20261223"], by: CalendarDates.parse("2026-12-23T20:00:00+01:00")!)
        && !GoogleCalendarBackend.over(["RRULE:FREQ=DAILY;COUNT=3"], by: Date.distantFuture))
    func says(_ reason: String) -> Bool { GoogleCalendarBackend.refused(["code": 403, "errors": [["reason": reason]]]) }
    try checks.check("Not allowed is a refusal, too many requests is not", says("forbiddenForNonOrganizer") && says("requiredAccessLevel") && !says("rateLimitExceeded") && !says("quotaExceeded") && !GoogleCalendarBackend.refused([:]))
    // Another change of the same series before Google has the first one: refused and said, and it goes once the first is there.
    let pair = try OutboxStory(0, root.appendingPathComponent("series-pair"), calm: true), google = pair.google, start = pair.day.addingTimeInterval(20 * 3600)
    google.globalRev += 1
    google.rawByCal["cal"]!["ser"] = .init(id: "ser", json: ["id": "ser", "etag": "\"v\(google.globalRev)\"", "status": "confirmed", "summary": "Serie", "organizer": ["self": true],
        "start": ["dateTime": CalendarDates.text(start), "timeZone": "Europe/Madrid"], "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600)), "timeZone": "Europe/Madrid"],
        "recurrence": ["RRULE:FREQ=DAILY;COUNT=10"]], revision: google.globalRev, deleted: false, isMaster: true, seriesID: nil)
    pair.backend.syncNow(force: true)
    try pair.spin("la serie") { pair.shown().filter { $0.title == "Serie" }.count > 2 }
    let days = pair.shown().filter { $0.title == "Serie" }.sorted { $0.start < $1.start }
    var first = days[1], later = days[2]; first.title = "Desde mañana"; later.title = "Desde pasado"
    _ = try pair.backend.saveSeriesInBackground(first, occurrence: days[1], scope: .following) { _ in }
    try pair.rest()
    let kept = [pair.backend.held(days[2], to: later), pair.backend.held(days[2], to: nil), pair.backend.held(days[0], to: later)]
    // That day by itself is going to the new series: neither.
    var alone: [String] = [], only = days[2]; only.title = "Solo hoy"
    pair.backend.saveInBackground(only, replacing: days[2]) { if case let .failure(error) = $0 { alone.append(error.localizedDescription) } }
    pair.backend.deleteShown(days[2]) { if let error = $0 { alone.append(error.localizedDescription) } }
    try pair.spin("los dos avisos") { alone.count == 2 }
    var said: [String] = []
    do { _ = try pair.backend.saveSeriesInBackground(later, occurrence: days[2], scope: .following) { _ in } } catch { said.append(error.localizedDescription) }
    do { _ = try pair.backend.deleteSeriesInBackground(days[2], scope: .all) { _ in } } catch { said.append(error.localizedDescription) }
    try pair.settle(); try pair.spin("la serie nueva") { pair.shown().contains { $0.title == "Desde mañana" && $0.originalStart != days[1].originalStart && !$0.seriesID.isEmpty && $0.seriesID != "ser" } }
    let next = pair.shown().filter { $0.title == "Desde mañana" }.sorted { $0.start < $1.start }.last!
    var again = next; again.title = "Desde pasado"
    _ = try pair.backend.saveSeriesInBackground(again, occurrence: next, scope: .following) { _ in }
    try pair.settle()
    let names = google.rawByCal["cal"]!.values.filter { !$0.deleted && $0.isMaster }.compactMap { $0.json["summary"] as? String }.sorted()
    try checks.check("One change of a series at a time: the next one waits for Ángel, and no day is twice (\(said.first ?? "-"), \(names))",
        kept == [[.this, .following, .all], [.this, .following, .all], [.following, .all]] && alone.allSatisfy { $0.contains("aún no ha llegado a Google") } && said.count == 2 && said.allSatisfy { $0.contains("aún no ha llegado a Google") } && names == ["Desde mañana", "Desde pasado", "Serie"])
    // Two «Todos» in a row with no network: both, in order, though they were said from different days.
    let both = try OutboxStory(0, root.appendingPathComponent("series-both"), calm: true)
    both.google.globalRev += 1
    both.google.rawByCal["cal"]!["ser"] = .init(id: "ser", json: ["id": "ser", "etag": "\"v\(both.google.globalRev)\"", "status": "confirmed", "summary": "Serie", "organizer": ["self": true],
        "start": ["dateTime": CalendarDates.text(start), "timeZone": "Europe/Madrid"], "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600)), "timeZone": "Europe/Madrid"],
        "recurrence": ["RRULE:FREQ=DAILY;COUNT=10"]], revision: both.google.globalRev, deleted: false, isMaster: true, seriesID: nil)
    both.backend.syncNow(force: true)
    try both.spin("la serie") { both.shown().filter { $0.title == "Serie" }.count > 2 }
    let its = both.shown().filter { $0.title == "Serie" }.sorted { $0.start < $1.start }
    var named = its[1], painted = its[2]; named.title = "Otra"; painted.colorID = "5"
    _ = try both.backend.saveSeriesInBackground(named, occurrence: its[1], scope: .all) { _ in }
    try both.rest(); let passed = both.gate.passed; both.gate.open(.lost); try both.spin("la respuesta") { both.gate.passed > passed }
    _ = try both.backend.saveSeriesInBackground(painted, occurrence: its[2], scope: .all) { _ in }
    let open = both.backend.held(its[0], to: painted)
    // Both move it, over the hours it had: the second would go on from the first.
    func moved(_ event: CalendarEvent, _ hours: Double) -> CalendarEvent {
        var fields = event; fields.start = CalendarDates.text(CalendarDates.parse(event.start)!.addingTimeInterval(hours * 3600)); fields.end = CalendarDates.text(CalendarDates.parse(event.end)!.addingTimeInterval(hours * 3600)); return fields
    }
    var added = false
    _ = try both.backend.saveSeriesInBackground(moved(its[1], 1), occurrence: its[1], scope: .all) { _ in }
    do { _ = try both.backend.saveSeriesInBackground(moved(its[2], 2), occurrence: its[2], scope: .all) { _ in }; added = true } catch {}
    try both.settle()
    let left = both.google.rawByCal["cal"]!["ser"]!.json, order = both.google.snapshotCalls().filter { $0.method == "PATCH" && $0.status == 200 }.count
    try checks.check("Two «Todos» in a row are both made (\(left["summary"] ?? "-"), \(left["colorId"] ?? "-"))", left["summary"] as? String == "Otra" && left["colorId"] as? String == "5" && order == 3 && !added && open == [.following]
        && ((left["start"] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse) == start.addingTimeInterval(3600))

    if !wrong.isEmpty { fputs(wrong.joined(separator: "\n") + "\n", stderr) }
    try checks.check("«Este y los siguientes» leaves one new series with its room, whatever fails or closes on the way (\(wrong.first ?? "30"))", wrong.isEmpty)
}

/// «Todos», with guests who are told: whatever happens to its answer it moves once and they hear of it once; and nobody he did not see is written to.
func seriesWholeChecks(_ root: URL, _ checks: Checks) throws {
    let guest: [String: Any] = ["email": "ana@example.com"]
    func story(_ name: String) throws -> (OutboxStory, [CalendarEvent], Date) {
        let story = try OutboxStory(0, root.appendingPathComponent(name), calm: true), google = story.google, start = story.day.addingTimeInterval(16 * 3600)
        google.globalRev += 1
        google.rawByCal["cal"]!["ser"] = .init(id: "ser", json: ["id": "ser", "etag": "\"v\(google.globalRev)\"", "status": "confirmed", "summary": "Serie", "organizer": ["self": true],
            "start": ["dateTime": CalendarDates.text(start), "timeZone": "Europe/Madrid"], "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600)), "timeZone": "Europe/Madrid"],
            "recurrence": ["RRULE:FREQ=DAILY;COUNT=10"], "attendees": [guest]], revision: google.globalRev, deleted: false, isMaster: true, seriesID: nil)
        story.backend.syncNow(force: true)
        try story.spin("la serie") { story.shown().filter { $0.title == "Serie" }.count > 1 }
        return (story, story.shown().filter { $0.title == "Serie" }.sorted { $0.start < $1.start }, start)
    }
    func later(_ event: CalendarEvent) -> CalendarEvent {
        var fields = event; fields.tellsGuests = true
        fields.start = CalendarDates.text(CalendarDates.parse(event.start)!.addingTimeInterval(3600)); fields.end = CalendarDates.text(CalendarDates.parse(event.end)!.addingTimeInterval(3600))
        return fields
    }
    func begins(_ google: SyncTokenGoogleDouble) -> Date? { ((google.rawByCal["cal"]!["ser"]?.json["start"] as? [String: Any])?["dateTime"] as? String).flatMap(CalendarDates.parse) }
    func mails(_ google: SyncTokenGoogleDouble) -> Int { google.snapshotCalls().filter { $0.method != "GET" && $0.status < 300 && $0.query.contains("sendUpdates=all") }.count }
    enum Trouble { case dies(arrived: Bool), network(OutboxGate.End) }
    var wrong: [String] = []
    for (name, trouble) in [("se cierra, sin llegar", Trouble.dies(arrived: false)), ("se cierra, llegada", .dies(arrived: true)), ("sin red", .network(.lost)), ("respuesta perdida", .network(.answerLost)), ("ocupado", .network(.busy))] {
        let (one, days, start) = try story("series-whole")
        _ = try one.backend.saveSeriesInBackground(later(days[1]), occurrence: days[1], scope: .all) { _ in }
        try one.rest()
        switch trouble {
        case let .dies(arrived): try one.die(arrived: arrived)
        case let .network(end): let before = one.gate.passed; one.gate.open(end); try one.spin("la respuesta") { one.gate.passed > before }
        }
        try one.settle()
        if begins(one.google) != start.addingTimeInterval(3600) || mails(one.google) != 1 { wrong.append("\(name): \(begins(one.google).map { "\($0.timeIntervalSince(start) / 3600) h" } ?? "-"), \(mails(one.google)) correos") }
    }
    if !wrong.isEmpty { fputs(wrong.joined(separator: "\n") + "\n", stderr) }
    try checks.check("«Todos» moves the series once and its guests hear of it once, whatever happens to the answer (\(wrong.first ?? "5"))", wrong.isEmpty)

    // A room added meanwhile is nobody to write to; and one that left the list, neither.
    let (room, seen, first) = try story("series-room")
    room.google.rawByCal["cal"]!["ser"]!.json["attendees"] = [["email": "sala@resource.calendar.google.com", "resource": true]]
    _ = try room.backend.saveSeriesInBackground(later(seen[1]), occurrence: seen[1], scope: .all) { _ in }
    try room.settle()
    try checks.check("A room added meanwhile, or a guest gone, does not hold it", begins(room.google) == first.addingTimeInterval(3600))
    // Moved in Google between two tries: neither where it was nor where he asked.
    let (moved, theirs, was) = try story("series-moved"); var told = ""
    _ = try moved.backend.saveSeriesInBackground(later(theirs[1]), occurrence: theirs[1], scope: .all) { if case let .failure(error) = $0 { told = error.localizedDescription } }
    try moved.rest(); let answered = moved.gate.passed
    moved.google.rawByCal["cal"]!["ser"]!.json["start"] = ["dateTime": CalendarDates.text(was.addingTimeInterval(-7200)), "timeZone": "Europe/Madrid"]
    moved.gate.open(.lost); try moved.spin("la respuesta") { moved.gate.passed > answered }
    try moved.settle()
    try checks.check("Moved in Google meanwhile, it is left there and said (\(told))", begins(moved.google) == was.addingTimeInterval(-7200) && mails(moved.google) == 0 && told.contains("cambió en Google"))
    // Queued by a version that knew neither.
    var older = GoogleOutboxOp(opID: "1", kind: .saveSeries, calendarID: "cal", eventID: "ser", generation: 1, event: theirs[1], createdAt: Date()); older.tells = true; older.seriesStart = "x"
    var plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as! [String: Any]; plain["tells"] = nil; plain["seriesStart"] = nil
    let queue = root.appendingPathComponent("series-older"); try FileManager.default.createDirectory(at: queue, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: [plain]).write(to: queue.appendingPathComponent("google-calendar-outbox.json"))
    let read = GoogleCalendarOutbox(directory: queue).snapshotAll()
    try checks.check("A queue of a version before is read whole", read.count == 1 && read[0].tells == nil && read[0].seriesStart == nil && read[0].event == theirs[1])

    // Only its Meet, and the first try does not arrive: it is not taken for made.
    let (meet, all, _) = try story("series-meet")
    var video = all[1]; video.addMeet = true; video.tellsGuests = true
    _ = try meet.backend.saveSeriesInBackground(video, occurrence: all[1], scope: .all) { _ in }
    try meet.rest(); let tried = meet.gate.passed; meet.gate.open(.busy); try meet.spin("la respuesta") { meet.gate.passed > tried }
    try meet.settle()
    try checks.check("A Meet that did not get there is asked for again", meet.google.rawByCal["cal"]!["ser"]!.json["conferenceData"] != nil)
    // «Sin aviso» over the calendar's own reminders, that are in no list.
    let (quiet, ring, _) = try story("series-quiet")
    quiet.google.rawByCal["cal"]!["ser"]!.json["reminders"] = ["useDefault": true]
    var loud = ring[1], none = ring[1]; loud.reminderMinutes = 10; none.reminderMinutes = nil
    _ = try quiet.backend.saveSeriesInBackground(none, occurrence: loud, scope: .all) { _ in }
    try quiet.rest(); let knocked = quiet.gate.passed; quiet.gate.open(.busy); try quiet.spin("la respuesta") { quiet.gate.passed > knocked }
    try quiet.settle()
    try checks.check("«Sin aviso» that did not get there is asked for again", (quiet.google.rawByCal["cal"]!["ser"]!.json["reminders"] as? [String: Any])?["useDefault"] as? Bool == false)
    // From a day with a title of its own: what is not sent does not count.
    let (own, week, began) = try story("series-own")
    var renamed = week[1]; renamed.title = "Solo hoy"
    var shifted = later(renamed); shifted.title = renamed.title
    _ = try own.backend.saveSeriesInBackground(shifted, occurrence: renamed, scope: .all) { _ in }
    try own.rest(); let sent = own.gate.passed; own.gate.open(.answerLost); try own.spin("la respuesta") { own.gate.passed > sent }
    try own.settle()
    try checks.check("From a day of its own title, it moves once and is told once (\(mails(own.google)))", begins(own.google) == began.addingTimeInterval(3600) && mails(own.google) == 1 && own.google.rawByCal["cal"]!["ser"]!.json["summary"] as? String == "Serie")
    // Only to another calendar: Google writes then too.
    let (other, set, _) = try story("series-goes"); var held = ""
    other.google.rawByCal["cal"]!["ser"]!.json["attendees"] = [guest, ["email": "luis@example.com"]]
    var elsewhere = set[1]; elsewhere.calendarID = "work"; elsewhere.tellsGuests = true
    _ = try other.backend.saveSeriesInBackground(elsewhere, occurrence: set[1], scope: .all) { if case let .failure(error) = $0 { held = error.localizedDescription } }
    try other.settle()
    try checks.check("Taken to another calendar, nobody unseen is written to either (\(held))", held.contains("luis@example.com") && other.google.rawByCal["work"]!["ser"] == nil && mails(other.google) == 0)

    let (added, days, start) = try story("series-added"); var said = ""
    _ = try added.backend.saveSeriesInBackground(later(days[1]), occurrence: days[1], scope: .all) { if case let .failure(error) = $0 { said = error.localizedDescription } }
    try added.rest(); let before = added.gate.passed
    added.google.rawByCal["cal"]!["ser"]!.json["attendees"] = [guest, ["email": "luis@example.com"]]
    added.gate.open(.lost); try added.spin("la respuesta") { added.gate.passed > before }
    try added.settle()
    try checks.check("Somebody invited meanwhile is not written to, and it is said (\(said))", begins(added.google) == start && mails(added.google) == 0 && said.contains("luis@example.com"))

    let (cut, shown, _) = try story("series-cut"); var refused = ""
    var fields = shown[1]; fields.title = "Desde mañana"; fields.tellsGuests = true
    cut.google.force412EventID = "ser"
    _ = try cut.backend.saveSeriesInBackground(fields, occurrence: shown[1], scope: .following) { if case let .failure(error) = $0 { refused = error.localizedDescription } }
    try cut.settle()
    let calls = cut.google.snapshotCalls().filter { $0.method != "GET" }, invited = calls.contains { $0.method == "POST" && $0.path.hasSuffix("/events") && $0.query.contains("sendUpdates=all") }
    try checks.check("A new series taken back tells those it had invited, and he hears of it (\(refused))", refused.contains("se les ha avisado") && invited && calls.contains { $0.method == "DELETE" && $0.query.contains("sendUpdates=all") })
}

/// A video call asked for and taken back while Google has not said whether it made it, and what is deleted: nobody hears of what he did not see.
func meetTakenBackChecks(_ root: URL, _ checks: Checks) throws {
    let guest: [String: Any] = ["email": "ana@example.com"]
    func story(_ name: String, series: Bool = false) throws -> (OutboxStory, CalendarEvent) {
        let story = try OutboxStory(0, root.appendingPathComponent(name), calm: true), google = story.google, start = story.day.addingTimeInterval(16 * 3600)
        google.globalRev += 1
        var json: [String: Any] = ["id": "cita", "etag": "\"v\(google.globalRev)\"", "status": "confirmed", "summary": "Cita", "organizer": ["self": true], "attendees": [guest],
            "start": ["dateTime": CalendarDates.text(start), "timeZone": "Europe/Madrid"], "end": ["dateTime": CalendarDates.text(start.addingTimeInterval(3600)), "timeZone": "Europe/Madrid"]]
        if series { json["recurrence"] = ["RRULE:FREQ=DAILY;COUNT=10"] }
        google.rawByCal["cal"]!["cita"] = .init(id: "cita", json: json, revision: google.globalRev, deleted: false, isMaster: series, seriesID: nil)
        story.backend.syncNow(force: true)
        try story.spin("la cita") { story.shown().filter { $0.title == "Cita" }.count > (series ? 1 : 0) }
        return (story, story.shown().filter { $0.title == "Cita" }.sorted { $0.start < $1.start }[series ? 1 : 0])
    }
    func call(_ story: OutboxStory) -> [String: Any]? { story.google.rawByCal["cal"]!["cita"]!.json["conferenceData"] as? [String: Any] }
    func ask(_ story: OutboxStory, _ event: CalendarEvent, _ said: @escaping (Error?) -> Void = { _ in }) {
        var video = event; video.addMeet = true; video.tellsGuests = true
        story.backend.saveInBackground(video, replacing: event) { if case let .failure(error) = $0 { said(error) } }
    }
    func answer(_ story: OutboxStory, _ end: OutboxGate.End) throws { try story.rest(); guard story.gate.knocking else { return }; let before = story.gate.passed; story.gate.open(end); try story.spin("la respuesta") { story.gate.passed > before } }
    /// As «Deshacer» sends it: over the event as it reads, whose call was asked for and has no link yet.
    func takeBack(_ story: OutboxStory, _ said: @escaping (Error?) -> Void) {
        var now = story.shown().first { $0.title == "Cita" }!; now.addMeet = now.meetURL.isEmpty
        var back = now; back.addMeet = false; back.meetURL = ""; back.tellsGuests = true
        story.backend.saveInBackground(back, replacing: now) { if case let .failure(error) = $0 { said(error) } }
    }
    var wrong: [String] = []
    for (name, first) in [("sin red", OutboxGate.End.lost), ("respuesta perdida", .answerLost), ("ocupado", .busy), ("hecha, aún sin enlace", .fine)] {
        for (again, second) in [("bien", OutboxGate.End.fine), ("sin red", .lost), ("respuesta perdida", .answerLost)] {
            let (one, event) = try story("meet-\(first)-\(second)"); var failed: [String] = []
            ask(one, event) { failed.append("\($0!)") }; try answer(one, first)
            takeBack(one) { failed.append("\($0!)") }
            // What was asked for gets there first; then, the way back.
            if first != .fine { try answer(one, .fine) }
            try answer(one, second); try one.settle()
            if call(one) != nil || !failed.isEmpty { wrong.append("\(name), y al deshacer \(again): \(call(one) == nil ? "sin videollamada" : "la videollamada sigue") \(failed)") }
        }
    }
    // The app is closed between asking for it and taking it back.
    for arrived in [true, false] {
        let (one, event) = try story("meet-closed-\(arrived)"); var failed: [String] = []
        ask(one, event); try one.rest(); try one.die(arrived: arrived)
        takeBack(one) { failed.append("\($0!)") }; try one.settle()
        if call(one) != nil || !failed.isEmpty { wrong.append("cerrada\(arrived ? ", llegada" : ""): \(call(one) == nil ? "sin videollamada" : "la videollamada sigue") \(failed)") }
    }
    if !wrong.isEmpty { fputs(wrong.joined(separator: "\n") + "\n", stderr) }
    try checks.check("A video call taken back is gone, whatever happened to the answers or to the app (\(wrong.first ?? "14"))", wrong.isEmpty)

    let (early, event) = try story("meet-early"); early.backend.coalesceDelay = 0.2; let calls = early.google.snapshotCalls().count
    ask(early, event); takeBack(early) { _ in }; try early.settle()
    try checks.check("Taken back before it left, Google hears nothing", call(early) == nil && early.google.snapshotCalls()[calls...].allSatisfy { $0.method == "GET" })
    // Another change while it is on its way asks for no second one.
    let (named, block) = try story("meet-named"); ask(named, block); try answer(named, .fine); try named.settle()
    let made = (call(named)?["createRequest"] as? [String: Any])?["requestId"] as? String
    var now = named.shown().first { $0.title == "Cita" }!; now.addMeet = true
    var other = now; other.title = "Otro nombre"; other.tellsGuests = true
    named.backend.saveInBackground(other, replacing: now) { _ in }; try named.settle()
    try checks.check("Another change meanwhile keeps the same video call", made != nil && (call(named)?["createRequest"] as? [String: Any])?["requestId"] as? String == made
        && named.google.rawByCal["cal"]!["cita"]!.json["summary"] as? String == "Otro nombre")

    // Taken away and wanted back: another one is asked for; if its going never left, it is the same.
    let link: [String: Any] = ["entryPoints": [["entryPointType": "video", "uri": "https://meet.google.com/abc-defg-hij"]]]
    func linked(_ story: OutboxStory) throws {
        story.google.externalEdit(calID: "cal", eventID: "cita", summary: "Cita"); story.google.rawByCal["cal"]!["cita"]!.json["conferenceData"] = link
        story.backend.syncNow(force: true); try story.spin("el enlace") { story.shown().contains { $0.meetURL.hasSuffix("abc-defg-hij") } }
    }
    var back: [String] = []
    for (name, first) in [("quitada", OutboxGate.End.fine), ("sin red", .lost), ("respuesta perdida", .answerLost), ("sin salir", nil)] as [(String, OutboxGate.End?)] {
        let (one, _) = try story("meet-back-\(name.count)")
        try linked(one)
        if first == nil { one.backend.coalesceDelay = 0.2 }
        let event = one.shown().first { $0.title == "Cita" }!
        var bare = event; bare.meetURL = ""; bare.tellsGuests = true
        one.backend.saveInBackground(bare, replacing: event) { _ in }
        if let first { try answer(one, first) }
        let now = one.shown().first { $0.title == "Cita" }!; var again = now; again.addMeet = true; again.tellsGuests = true
        one.backend.saveInBackground(again, replacing: now) { _ in }; try one.settle()
        let same = (call(one)?["entryPoints"] as? [Any])?.isEmpty == false, new = call(one)?["createRequest"] != nil
        if first == nil ? !same || new : !new { back.append("\(name): \(call(one).map { "\($0.keys.sorted())" } ?? "sin videollamada")") }
    }
    try checks.check("A video call taken away and wanted back is there again (\(back.first ?? "4"))", back.isEmpty)

    // «Este y los siguientes» without its video call: the new series asks for none. With it, for its own.
    var split: [String] = []
    for keeps in [false, true] {
        let (one, _) = try story("meet-split-\(keeps)", series: true); try linked(one)
        let day = one.shown().filter { $0.title == "Cita" }.sorted { $0.start < $1.start }[1]
        var fields = day; fields.tellsGuests = true; if keeps { fields.colorID = "7" } else { fields.meetURL = "" }
        _ = try one.backend.saveSeriesInBackground(fields, occurrence: day, scope: .following) { _ in }; try one.settle()
        let made = one.google.rawByCal["cal"]!.values.filter { $0.id != "cita" && !$0.deleted && $0.isMaster }
        if made.count != 1 || (made.first?.json["conferenceData"] is [String: Any]) != keeps { split.append("\(keeps ? "con" : "sin"): \(made.count) series, \(made.first?.json["conferenceData"] ?? "sin videollamada")") }
    }
    try checks.check("«Este y los siguientes» without its video call makes none (\(split.first ?? "2"))", split.isEmpty)

    // What is taken away says that nobody is to be told.
    var silent: [String] = []
    for (name, series, remove) in [("uno", false, { try $0.backend.deleteInBackground($1) { _ in } }), ("este y los siguientes", true, { _ = try $0.backend.deleteSeriesInBackground($1, scope: .following) { _ in } }),
                                   ("todos", true, { _ = try $0.backend.deleteSeriesInBackground($1, scope: .all) { _ in } })] as [(String, Bool, (OutboxStory, CalendarEvent) throws -> Void)] {
        let (one, event) = try story("deleted-\(silent.count)-\(series)-\(name.count)", series: series), before = one.google.snapshotCalls().count
        try remove(one, event); try one.settle()
        let writes = one.google.snapshotCalls()[before...].filter { $0.method != "GET" }
        if writes.isEmpty || !writes.allSatisfy({ $0.query.contains("sendUpdates=none") }) { silent.append("\(name): \(writes.map { "\($0.method) \($0.query)" })") }
    }
    try checks.check("Deleting one, the following ones or all of them asks Google to tell nobody (\(silent.first ?? "3"))", silent.isEmpty)
}
