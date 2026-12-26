import AppKit
@testable import AppShell
@testable import DesktopComposition
import CalendarDomain
import Sessions
import SyncDomain

@MainActor private final class Board: NoticeBoard {
    var idle: TimeInterval? = 5, asked = 0, on: [HourNotice] = [], total = 0, refuses = false
    func ask() { asked += 1 }
    func show(_ notice: HourNotice, done: @escaping @MainActor (Bool) -> Void) { if !refuses { on.append(notice); total += 1 }; done(!refuses) }
    func keep(_ ids: Set<String>) { on.removeAll { !ids.contains($0.id) } }
    func clear() { on = [] }
}
private final class Shelf: SyncStore { var data: Data?; func load() throws -> Data? { data }; func save(_ new: Data) throws { data = new } }

/// The hour of a block on the Mac, with the real calendar, sessions and photo; the system's notification centre is a double.
@MainActor func organizerNoticeChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root), organizer = fixture.organizer, service = fixture.service, board = Board()
    defer { organizer.stopSync(); organizer.stop() }
    func hour(_ h: Double) -> Date { fixture.today.addingTimeInterval((h * 3600).rounded()) }
    func stand(at h: Double) { fixture.clock.now = hour(h).timeIntervalSince1970 * 1000; organizer.render() }
    func add(_ title: String, _ from: Double, _ to: Double, foreign: Bool = false, _ edit: (inout CalendarEvent) -> Void = { _ in }) -> String {
        var event = fixture.event(title, hour(from), hour(to), foreign: foreign); edit(&event); service.events.append(event); return event.eventID
    }
    func hours(_ id: String) -> [Double]? { service.events.first { $0.eventID == id }.map { [$0.start, $0.end].compactMap(CalendarDates.parse).map { $0.timeIntervalSince(fixture.today) / 3600 } } }
    let minute = 1 / 60.0
    stand(at: 9)
    let pay = add("Conectar pagos", 10, 11), post = add("Correos", 11, 12), lunch = add("Comer con Ana", 13, 14, foreign: true)
    let call = add("Daily", 16, 16.5, foreign: true) { $0.meetURL = "https://meet.google.com/abc-defg-hij" }
    _ = add("Gimnasio de cada semana", 17, 18) { $0.recurrent = true }
    guard try fixture.start() else { throw NSError(domain: "organizer did not start", code: 1) }
    let shelf = MemorySyncTransport(), phone = try SyncClient(transport: shelf, queue: Shelf(), photo: Shelf(), now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    try organizer.startSync(["icloud": shelf])
    func photo() -> [SyncAlert]? { var over = false; Task { await organizer.sync!.desk.sync(); await phone.sync(); over = true }; spin { over }; return phone.picture.alerts }
    try check("notice: without a notification centre nothing is kept nor said", photo() == nil)
    var notices = OrganizerNotices(organizer, board: board); organizer.notices = notices; organizer.render()
    try check("notice: at rest, one timer five minutes before the next one", photo() == nil && board.asked == 0 && notices.wake.map { abs($0.fireDate.timeIntervalSinceNow - 55 * 60) < 5 } == true)

    stand(at: 10 - 5 * minute)
    try check("notice: at the Mac, it tells the iPhone that this one is its own", photo() == [SyncAlert(block: pay, start: hour(10))] && board.on.isEmpty)
    stand(at: 10)
    try check("notice: on the hour, once, with its name, its hours and its two buttons", board.on.map(\.title) == ["Conectar pagos"] && board.on[0].body == "10:00 – 11:00" && !board.on[0].join && board.on[0].later
        && photo() == [SyncAlert(block: pay, start: hour(10))])
    // Seen only if he touches the Mac afterwards. Until then it looks, without a render.
    func after(_ seconds: Double) { fixture.clock.now += seconds * 1000 }
    after(4); notices.glance(); let before = photo(); after(2); board.idle = 60; notices.glance()
    try check("notice: on screen it is not given: what he typed until then does not count", before == [SyncAlert(block: pay, start: hour(10))] && photo() == before && notices.watch != nil)
    board.idle = 1; notices.glance()
    try check("notice: he goes on typing: given, said at once, and it looks no more", spin { photo() == [SyncAlert(block: pay, start: hour(10), given: true)] } && notices.watch == nil); board.idle = 5
    organizer.render(); stand(at: 10 + minute)
    try check("notice: never twice", board.total == 1)

    // «En 15 min».
    notices.answer(.later, pay, hour(10))
    try check("notice: «En 15 min» moves it and pushes the next one; what it said is taken away", spin { hours(pay)?.first == 10.25 && hours(post) == [11.25, 12.25] } && { organizer.render(); return board.on.isEmpty }())
    stand(at: 10.25 - 5 * minute)
    try check("notice: and the new hour is the Mac's too", photo() == [SyncAlert(block: pay, start: hour(10.25))])
    notices.answer(.later, pay, hour(10)); notices.answer(.start, pay, hour(10))
    try check("notice: the old notice pressed again changes nothing", hours(pay)?.first == 10.25 && organizer.openSession == nil)
    // He goes away, and the Mac says so before the hour.
    board.idle = 200; organizer.render()
    try check("notice: he has left: the iPhone's again", photo() == nil)
    board.idle = 5; stand(at: 10.25)
    try check("notice: and at the hour the Mac says nothing", board.total == 1 && photo() == nil)
    notices.answer(.start, pay, hour(10.25))
    try check("notice: «Empezar» starts it", organizer.openSession.flatMap(organizer.sessionBlock) == pay && organizer.openSession?.phase == "running")
    let session = organizer.openSession?.id; notices.answer(.start, pay, hour(10.25))
    try check("notice: pressed again, the same session", organizer.openSession?.id == session && fixture.runtime.sessions.records().isEmpty)

    // Working: the next one is not said, neither here nor there.
    service.events[service.events.firstIndex { $0.eventID == pay }!].end = CalendarDates.text(hour(11.5)); stand(at: 11.25 - 5 * minute); _ = photo()
    let next = try unwrap(organizer.todayEvents.first { $0.eventID == post }.flatMap { CalendarDates.parse($0.start) })
    fixture.clock.now = next.addingTimeInterval(-60).timeIntervalSince1970 * 1000; organizer.render(); fixture.clock.now = next.timeIntervalSince1970 * 1000; organizer.render()
    try check("notice: working, nothing is shown, and it is not taken for given", board.total == 1 && photo()?.contains(SyncAlert(block: post, start: next)) == true)
    // A pause left open does not keep the day quiet.
    fixture.clock.now = next.addingTimeInterval(300).timeIntervalSince1970 * 1000; organizer.pauseBlock(pay)
    try check("notice: it comes when he stops working, five minutes late", board.on.map(\.title) == ["Correos"] && board.total == 2 && { let late = photo()?.first { $0.block == post }; return late?.given == false && late?.since == next.addingTimeInterval(300) }())
    notices.answer(.close, post, next)
    try check("notice: closed by him, it is seen", spin { photo()?.contains(SyncAlert(block: post, start: next, given: true)) == true })
    let last = add("Danza", 14, 15); stand(at: 14 - 5 * minute); stand(at: 14)
    try check("notice: other people's events say nothing; with a pause open his block does", board.on.map(\.title) == ["Danza"] && !board.on.contains { $0.event == lunch })
    // The app closed and opened with it on screen: first without having read the day.
    service.loading = true; notices = OrganizerNotices(organizer, board: board); organizer.notices = notices; organizer.render()
    try check("notice: a day not read yet takes nothing away", !organizer.todayReading.ready && board.on.map(\.title) == ["Danza"]); service.loading = false
    notices = OrganizerNotices(organizer, board: board); organizer.notices = notices; organizer.render()
    try check("notice: one of an earlier run stays while it is true, and is not given again", board.on.map(\.title) == ["Danza"] && board.total == 3)
    // The calendar fails later, and gives an empty day.
    let cache = organizer.googleCache; organizer.googleCache = []; service.loading = true; organizer.render()
    try check("notice: nor does one that fails later", organizer.todayEvents.isEmpty && board.on.map(\.title) == ["Danza"]); service.loading = false; organizer.googleCache = cache; organizer.render()
    var opened = 0; organizer.showWindow = { opened += 1 }; let shell = fixture.app.shell!
    notices.answer(.start, last, hour(14))
    try check("notice: «Empezar» with another open asks, as in the window, and opens it", opened == 1 && organizer.openSession.flatMap(organizer.sessionBlock) == pay && shell.view.undoButton.title == "Terminar y cambiar" && !shell.view.undoButton.isHidden)
    shell.undoNotice()
    try check("notice: and then changes; the one of the earlier run goes", spin { organizer.openSession.flatMap(organizer.sessionBlock) == last } && fixture.runtime.sessions.records().count == 1 && { organizer.render(); return board.on.isEmpty }())
    organizer.finishOpen(); notices.answer(.start, last, hour(14))
    try check("notice: a finished block is not started again", organizer.openSession == nil && fixture.runtime.sessions.records().count == 2)

    // Meetings.
    var links: [String] = []; organizer.openURL = { links.append($0.absoluteString) }
    stand(at: 16 - 6 * minute); stand(at: 16 - 2 * minute); let had = board.total; stand(at: 16 - minute)
    try check("notice: a meeting with a link, a minute before and with «Unirse»", had == 3 && board.on.last?.title == "Daily" && board.on.last?.join == true && links.isEmpty)
    notices.answer(.join, call, hour(16))
    try check("notice: «Unirse» opens it", links == ["https://meet.google.com/abc-defg-hij"])
    stand(at: 16.5)
    try check("notice: over, it is taken away; a weekly event says nothing", board.on.isEmpty && { stand(at: 17 - minute); stand(at: 17); return board.total == 4 }())

    // «En 15 min» would leave another one under it: there is no room later.
    let late = add("Repasar", 22.5, 23), end = add("Leer", 23, 24); stand(at: 22.5 - 5 * minute); stand(at: 22.5)
    try check("notice: when another would be left under it, with no room later, it is not offered", board.on.last?.event == late && board.on.last?.later == false)
    notices.answer(.later, late, hour(22.5))
    try check("notice: and pressed in an old one it moves nothing, and comes back saying so", hours(late)?.first == 22.5 && hours(end) == [23, 24] && board.on.last?.body == "No cabe en 15 min." && board.on.last?.later == false)
    service.events.removeAll { [late, end].contains($0.eventID) }; stand(at: 17.5)
    // Guests or a room: Google would write to them. They are a wall, as a meeting: neither moved nor covered.
    let task = fixture.taskID("t4"), alone = add("Solo", 18, 19), ana = add("Con Ana", 19, 20) { $0.url = OrganizerPlan.blockURL(taskID: task); $0.hasOtherAttendees = true; $0.attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")] }
    stand(at: 18 - 5 * minute); stand(at: 18); let offered = board.on.last { $0.event == alone }?.later
    notices.answer(.later, alone, hour(18)); let back = board.on.last?.body; stand(at: 19 - 5 * minute); stand(at: 19); let hers = board.on.last { $0.event == ana }
    notices.answer(.later, ana, hour(19)); organizer.render()
    try check("notice: with a block with guests behind there are no fifteen minutes later: it neither jumps over it nor moves it", offered == false && hours(alone) == [18, 19] && back == "No cabe en 15 min." && hers?.later == false && hours(ana) == [19, 20])
    notices.answer(.start, ana, hour(19)); organizer.finishOpen(); _ = spin(timeout: 0.3) { false }
    try check("notice: «Empezar» on it writes no other hour", hours(ana) == [19, 20] && organizer.openSession == nil)
    let room = add("En la sala", 20, 21) { $0.hasRoom = true }; service.events.removeAll { $0.eventID == alone }; stand(at: 20 - 5 * minute); stand(at: 20); notices.answer(.later, room, hour(20)); organizer.render()
    try check("notice: nor is one with a room", board.on.last { $0.event == room }?.later == false && hours(room) == [20, 21])
    service.events.removeAll { [room, ana].contains($0.eventID) }; stand(at: 19.5); board.total = 3

    // Nobody comes back: two minutes later it stops looking, says nothing, and the notice stays.
    let gone = add("Nadie", 19.75, 19.9); stand(at: 19.75 - 5 * minute); board.idle = 30; stand(at: 19.75); after(121); board.idle = 151; notices.glance()
    try check("notice: nobody there: not given, and it stops looking", photo()?.first { $0.block == gone }?.given == false && notices.watch == nil && board.on.last?.event == gone)
    service.events.removeAll { $0.eventID == gone }; board.idle = 5; stand(at: 19.95); board.total = 3
    // The Mac cannot, sleeps or is refused.
    let night = add("Memoria", 20, 21); stand(at: 20 - 5 * minute); _ = photo()
    // While a pass is already on its way: it is said in the next one.
    let kept = phone.picture.alerts?.contains { $0.block == night } == true, before2 = Date(); Task { await organizer.sync!.desk.sync() }; notices.leave(); let took = Date().timeIntervalSince(before2)
    func heard() -> Bool { var over = false; Task { await phone.sync(); over = true }; spin { over }; return phone.picture.alerts?.contains { $0.block == night } != true }
    try check("notice: going to sleep nobody waits, and the iPhone gets its word back", kept && inTime(took, under: 0.1) && spin { heard() })
    // As when the system says that it sleeps: from the main queue, that does nothing else meanwhile.
    var said = false; DispatchQueue.main.async { notices.leave(); said = true }; try check("notice: also from the main queue", spin { said })
    board.idle = nil; stand(at: 20); try check("notice: locked, nothing", board.total == 3)
    board.idle = 5; let refused = add("Repaso", 22, 23); stand(at: 22 - 5 * minute); board.refuses = true; stand(at: 22)
    try check("notice: refused by the system, it goes back to the iPhone", board.total == 3 && photo()?.contains { $0.block == refused } != true)
    let wall = add("Cine", 23, 23.5, foreign: true); organizer.render(); let seen = opened; notices.answer(.later, refused, hour(22)); board.refuses = false
    try check("notice: when it cannot say why it did not move, it opens the window there", opened == seen + 1 && hours(refused) == [22, 23])
    service.events.removeAll { $0.eventID == wall }; organizer.render()
    // A timer of its own that goes on past its time: for the iPhone it has no end, and what is counted is the same. One of a block keeps it.
    func past(_ from: Double, _ length: Double) throws -> SyncWork? {
        fixture.clock.now = hour(from + length).addingTimeInterval(5).timeIntervalSince1970 * 1000; try organizer.runtime.sessions.tick(); organizer.sessionChanged(); organizer.render(); _ = photo(); return phone.picture.work
    }
    try fixture.runtime.commands.configure(SessionConfiguration(minutes: 30, mode: "timer", kind: "deep"))
    try fixture.runtime.commands.start(objective: "Suelta"); _ = photo(); let timed = phone.picture.work?.target, late30 = try past(22, 0.5)
    try check("notice: a loose timer past its time is sent without an end", timed == 1800 && late30?.running == true && late30?.target == nil && late30.map { Int($0.elapsed(at: hour(22.5))) } == 1800)
    organizer.finishOpen(); stand(at: 22.6); organizer.startBlock(refused); let long = try past(22.6, 0.4)
    try check("notice: that of a block keeps its end", long?.running == true && long?.target != nil); organizer.finishOpen()
    // Turned off, or without a banner, since the last look.
    var asked = 0, answers: [Bool] = []; Task { answers = [await BlockNoticeCenter.give({ false }) { asked += 1 }, await BlockNoticeCenter.give({ true }) { asked += 1 }, await BlockNoticeCenter.give({ true }) { throw NSError(domain: "no", code: 1) }] }
    try check("notice: what he would not see is not given, nor asked for", spin { answers == [false, true, false] } && asked == 1
        && [BlockNoticeCenter.visible(.authorized, .enabled, .banner), BlockNoticeCenter.visible(.authorized, .enabled, .none), BlockNoticeCenter.visible(.authorized, .disabled, .banner), BlockNoticeCenter.visible(.denied, .enabled, .alert)] == [true, false, false, false])
    // Closed with one on screen that nobody has seen: it goes with the app, and the iPhone has its own back.
    let left = add("Cierre", 23.05, 23.2); stand(at: 23.02); stand(at: 23.05); let onScreen = board.on.contains { $0.event == left } && photo()?.contains { $0.block == left } == true; notices.close()
    try check("notice: closing, none is left behind", onScreen && board.on.isEmpty && spin { photo()?.contains { $0.block == left } != true }); service.events.removeAll { $0.eventID == left }
    board.asked = 0; notices.gesture(); try check("notice: nothing ahead, nothing to ask", board.asked == 0)
    _ = add("Lectura", 23.25, 23.5); organizer.render(); organizer.offerUndo("Bloque movido.") {}
    try check("notice: after a gesture of his, with one ahead, it asks", board.asked == 1)
}
private func unwrap<T>(_ value: T?) throws -> T { guard let value else { throw NSError(domain: "nil", code: 1) }; return value }
