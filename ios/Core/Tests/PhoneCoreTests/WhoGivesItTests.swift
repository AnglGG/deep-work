import SyncDomain
import XCTest
@testable import PhoneCore

/// The two devices around the hour of a block, second by second: what sounds, where and when. The rules are the real ones (`SyncAlertDuty`, `Connection`, `NoticePlan` and
/// `NoticeDesk`, with what it owes); the clock, iCloud, its pushes and both notification centres are doubles.
@MainActor private final class Centre: NoticeCentre {
    var pending: [NoticeRecord] = [], list: [NoticeRecord] = []
    func waiting() async -> [NoticeRecord] { pending }
    func given() async -> [NoticeRecord] { list }
    func add(_ n: PlannedNotice, now: Date) async throws { cancel([n.id]); pending.append(NoticeRecord(id: n.id, title: n.title, body: n.body, buttons: n.buttons, block: n.block, next: n.at)) }
    func cancel(_ ids: [String]) { pending.removeAll { ids.contains($0.id) } }
    func withdraw(_ ids: [String]) { list.removeAll { ids.contains($0.id) } }
    func correct(_ n: PlannedNotice) async {}
    func lift(_ id: String) async {}
    /// How many sound now.
    func pass(_ now: Date) -> Int { let due = pending.filter { $0.next! <= now }; cancel(due.map(\.id)); list += due; return due.count }
}
@MainActor private final class Stage {
    let calendar: Calendar, start: Date, transport = MemorySyncTransport(), store = MemoryAgendaStore()
    var now: Date, duty = SyncAlertDuty(), picture: SyncPicture, number = 0, phone: Connection!
    /// The Mac: seconds since he touched it when the clock was `touched`; asleep it does nothing; `net` is its connection.
    var touched: Date?, awake = true, net = true, unsent = false, working = false
    /// Its notices would be seen: neither turned off nor without a banner.
    var seen = true
    /// How long a push takes, or nil: lost.
    var push: () -> TimeInterval? = { 3 }
    private var arriving: [Date] = []
    private let centre = Centre(), desk: NoticeDesk, suite: String
    var log: [String] = []
    /// When the Mac put it on screen. He has seen it if he has touched the Mac since, or the notice.
    var shownAt: Date?, pressed = false
    var sawIt: Bool { pressed || shownAt.map { (touched ?? .distantPast) > $0 } ?? false }
    private let meeting: Bool
    init(folder: URL, meeting: Bool = false) throws {
        self.meeting = meeting
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        suite = folder.lastPathComponent + UUID().uuidString; desk = NoticeDesk(centre, memory: NoticeMemory(UserDefaults(suiteName: suite)))
        self.calendar = calendar; let today = Day(year: 2026, month: 12, day: 21); start = today.at(minutes: 600, calendar); now = start.addingTimeInterval(-900)
        picture = SyncPicture(days: SyncSpan(start: today.start(calendar), end: today.adding(14, calendar).start(calendar)), blocks: [SyncBlock(id: "a", title: "Conectar pagos", span: SyncSpan(start: start, end: start.addingTimeInterval(3600)), own: !meeting, meet: meeting ? "https://meet.example.com/x" : nil)])
        phone = try Connection(store: store, transport: transport, folder: folder, calendar: calendar) { [unowned self] in now }
    }
    deinit { UserDefaults().removePersistentDomain(forName: suite) }
    /// He presses the notice: a button, or he opens or closes it. The photo goes out at once, as in the app.
    func press() { pressed = true; if duty.give("a", start) { unsent = true } }
    /// A session of the Mac with no block. `target`: how long it is for; past it, the Mac says that it has no end.
    func work(_ on: Bool, _ target: Int? = nil) { working = on; picture.work = on ? SyncWork(block: nil, title: "Suelta", since: picture.work?.since ?? now, target: target) : nil; unsent = true }
    private var idle: TimeInterval? { awake ? touched.map { max(0, now.timeIntervalSince($0)) } : nil }
    private var day: [SyncAlertDuty.Moment] { picture.blocks.filter { !$0.finished && picture.work?.block != $0.id && $0.span.end > now }.map { SyncAlertDuty.Moment(block: $0.id, start: $0.span.start, at: $0.span.start.addingTimeInterval(meeting ? -60 : 0), waits: working && !meeting) } }
    func sound(_ device: String) { log.append(device + (now == start ? "" : String(format: " %+.0f s", now.timeIntervalSince(start)))) }
    func publish() async throws {
        unsent = true; guard net else { return }
        picture.alerts = duty.alerts.isEmpty ? nil : duty.alerts; number += 1; unsent = false
        try await transport.publish(SyncCoding.encode(SyncPhoto(log: 1, number: number, takenAt: now, picture: picture)))
        if let wait = push() { arriving.append(now.addingTimeInterval(wait)) }
    }
    /// The phone wakes up: as `Notices.place`.
    func wake() async {
        await phone.sync(); await desk.place(store.read(), now: now, calendar, counts: false)
    }
    func sleep(telling: Bool) async throws {
        if telling, duty.leave() { try await publish() }
        awake = false
    }
    func run(until end: TimeInterval, _ each: (TimeInterval) async throws -> Void = { _ in }) async throws {
        while now < start.addingTimeInterval(end) {
            now += 1
            try await each(now.timeIntervalSince(start))
            for _ in 0..<centre.pass(now) { sound("iPhone") }
            if awake {
                let before = duty.alerts
                for moment in duty.look(day, now: now, idle: idle) { if seen { sound("Mac"); shownAt = now }; duty.answered(moment, shown: seen, now: now) }
                if duty.alerts != before || unsent && net { try await publish() }
            }
            if arriving.contains(where: { $0 <= now }) { arriving.removeAll { $0 <= now }; await wake() }
        }
    }
}

@MainActor final class WhoGivesItTests: XCTestCase {
    private var folder = URL.temporaryDirectory
    override func setUp() async throws { folder = .temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }
    /// Both know the block, a quarter of an hour before.
    private func stage() async throws -> Stage { let s = try Stage(folder: folder); try await s.publish(); await s.wake(); return s }
    private func here(_ s: Stage) { s.touched = s.now }

    func testMacInUseOnlyTheMacOnTheHour() async throws {
        let s = try await stage(); try await s.run(until: 300) { _ in self.here(s) }
        XCTAssertEqual(s.log, ["Mac"]); XCTAssertLessThanOrEqual(s.number, 3, "one photo to keep it and one to say it was shown")
    }
    func testMacAsleepOnlyTheIPhoneOnTheHour() async throws {
        let s = try await stage(); s.awake = false; try await s.run(until: 300)
        XCTAssertEqual(s.log, ["iPhone"]); XCTAssertEqual(s.number, 1)
    }
    private func other(_ name: String, meeting: Bool = false) async throws -> Stage { let s = try Stage(folder: folder.appendingPathComponent(name), meeting: meeting); try await s.publish(); await s.wake(); return s }
    /// He gets up ten seconds before without locking it: the Mac shows it to nobody, and does not say that it was seen.
    func testNobodyInFrontWhenItComes() async throws {
        let s = try await stage(); try await s.run(until: 300) { t in if t <= -10 { self.here(s) } }
        XCTAssertEqual(s.log, ["Mac", "iPhone +120 s"]); XCTAssertFalse(s.sawIt)
        let meeting = try await other("b", meeting: true); try await meeting.run(until: 300) { t in if t <= -70 { self.here(meeting) } }
        XCTAssertEqual(meeting.log, ["Mac -60 s", "iPhone -15 s"], "before it begins")
        // The one in front sees it there, and only there.
        let there = try await other("c", meeting: true); try await there.run(until: 300) { _ in self.here(there) }; XCTAssertEqual(there.log, ["Mac -60 s"])
    }
    func testWhatSaysThatHeHasSeenIt() async throws {
        // Back in time; pressed without touching anything else; or reading without a move: twice, accepted.
        let back = try await stage(); try await back.run(until: 300) { t in if t <= -10 || t == 90 { self.here(back) } }; XCTAssertEqual(back.log, ["Mac"])
        let press = try await other("b"); try await press.run(until: 300) { t in if t <= -10 { self.here(press) }; if t == 20 { press.press() } }; XCTAssertEqual(press.log, ["Mac"])
        let still = try await other("c"); try await still.run(until: 300) { t in if t <= -10 || t == 200 { self.here(still) } }; XCTAssertEqual(still.log, ["Mac", "iPhone +120 s"])
        // Its word comes late.
        let slow = try await other("d"); try await slow.run(until: 300) { t in if t == 0 { slow.push = { 150 } }; self.here(slow) }; XCTAssertEqual(slow.log, ["Mac", "iPhone +120 s"])
        // Locked, or asleep, before anybody saw it: the iPhone's at once.
        let locked = try await other("e"); try await locked.run(until: 300) { t in if t <= -10 { self.here(locked) }; if t == 30 { try await locked.sleep(telling: true) } }; XCTAssertEqual(locked.log, ["Mac", "iPhone +34 s"])
    }
    /// Late, when a session ends: the iPhone counts from then.
    func testLateItIsHeldFromWhenItIsShown() async throws {
        let s = try await stage(); s.work(true); try await s.run(until: 700) { t in if t <= 295 { self.here(s) }; if t == 300 { s.work(false) } }
        XCTAssertEqual(s.log, ["Mac +300 s", "iPhone +420 s"])
    }
    /// A minute and a half before the end of the block, the iPhone's wait would go past it.
    func testNearItsEndTheIPhoneDoesNotWait() async throws {
        let s = try await stage(); s.work(true); try await s.run(until: 3700) { t in if t <= 3509 { self.here(s) }; if t == 3510 { s.work(false) } }
        XCTAssertEqual(s.log, ["Mac +3510 s", "iPhone +3514 s"])
    }
    func testMovedOrBegunMeanwhileItIsOwedByNobody() async throws {
        for (n, change) in [{ (s: Stage) in s.picture.blocks[0].span = SyncSpan(start: s.start.addingTimeInterval(1800), end: s.start.addingTimeInterval(5400)) }, { s in s.picture.blocks = [] }, { s in s.picture.work = SyncWork(block: "a", title: "Conectar pagos", since: s.now, target: 3600) }].enumerated() {
            let s = try await other("m\(n)"); try await s.run(until: 400) { t in if t <= -10 { self.here(s) }; if t == 30 { change(s); try await s.publish() } }
            XCTAssertEqual(s.log, ["Mac"], "\(n)")
        }
    }
    func testMacClosedOnlyTheIPhone() async throws {
        // Since before; and with him in front, a minute before.
        let s = try await stage(); s.awake = false; try await s.run(until: 300) { _ in self.here(s) }; XCTAssertEqual(s.log, ["iPhone"])
        // Closing does not wait for the network: its word may not go out.
        let quits = try Stage(folder: folder.appendingPathComponent("b")); try await quits.publish(); await quits.wake()
        try await quits.run(until: 300) { t in self.here(quits); if t == -60 { try await quits.sleep(telling: false) } }
        XCTAssertEqual(quits.log, ["iPhone +120 s"])
    }
    func testNobodyAtTheMacOnlyTheIPhoneAndNothingIsPublished() async throws {
        let s = try await stage(); here(s); try await s.run(until: 300)
        XCTAssertEqual(s.log, ["iPhone"]); XCTAssertEqual(s.number, 1)
    }
    func testWithoutNetworkTheIPhoneOnTheHourAndTheMacTooIfInUse() async throws {
        let s = try await stage(); s.net = false; try await s.run(until: 300) { _ in self.here(s) }
        XCTAssertEqual(s.log.sorted(), ["Mac", "iPhone"])
        let away = try Stage(folder: folder.appendingPathComponent("b")); try await away.publish(); await away.wake(); away.net = false; try await away.run(until: 300)
        XCTAssertEqual(away.log, ["iPhone"])
    }
    func testAsleepAfterKeepingItAndItsWordArrives() async throws {
        let s = try await stage()
        try await s.run(until: 300) { t in if t <= -60 { self.here(s) }; if t == -60 { try await s.sleep(telling: true) } }
        XCTAssertEqual(s.log, ["iPhone"], "on the hour")
    }
    /// The one case it comes late: the iPhone gave way and cannot know that the Mac died.
    func testAsleepAfterKeepingItAndItsWordIsLost() async throws {
        let s = try await stage()
        try await s.run(until: 300) { t in if t <= -60 { self.here(s) }; if t == -60 { try await s.sleep(telling: false) } }
        XCTAssertEqual(s.log, ["iPhone +120 s"])
        let lost = try Stage(folder: folder.appendingPathComponent("b")); try await lost.publish(); await lost.wake()
        try await lost.run(until: 300) { t in if t <= -60 { self.here(lost) }; if t == -60 { lost.push = { nil }; try await lost.sleep(telling: true) } }
        XCTAssertEqual(lost.log, ["iPhone +120 s"])
    }
    func testHeLeavesTheMacBeforeTheHour() async throws {
        let s = try await stage(); try await s.run(until: 300) { t in if t <= -240 { self.here(s) } }
        XCTAssertEqual(s.log, ["iPhone"], "seen a minute before: on the hour")
        // Seen only at the hour itself: at once, not two minutes later.
        let late = try Stage(folder: folder.appendingPathComponent("b")); try await late.publish(); await late.wake()
        try await late.run(until: 300) { t in if t <= -180 { self.here(late) } }
        XCTAssertEqual(late.log, ["iPhone +4 s"])
    }
    func testAWordThatArrivesAfterTheHourLosesNothing() async throws {
        for (delay, said) in [(70.0, "iPhone +11 s"), (185.0, "iPhone +120 s")] {
            let s = try Stage(folder: folder.appendingPathComponent("\(delay)")); try await s.publish(); await s.wake()
            try await s.run(until: 300) { t in if t <= -60 { self.here(s) }; if t == -60 { s.push = { delay }; try await s.sleep(telling: true) } }
            XCTAssertEqual(s.log, [said])
        }
    }
    func testTheIPhoneNeverHeardThatTheMacKeptItOrShowedIt() async throws {
        // Accepted: twice. Never none.
        let s = try await stage(); s.push = { nil }; try await s.run(until: 300) { _ in self.here(s) }
        XCTAssertEqual(s.log.sorted(), ["Mac", "iPhone"])
        let told = try Stage(folder: folder.appendingPathComponent("b")); try await told.publish(); await told.wake()
        try await told.run(until: 300) { t in if t == -200 { told.push = { nil } }; self.here(told) }
        XCTAssertEqual(told.log, ["Mac", "iPhone +120 s"])
        // Heard when it had already sounded here: it does not sound again.
        let after = try Stage(folder: folder.appendingPathComponent("c")); try await after.publish(); await after.wake(); after.push = { 310 }
        try await after.run(until: 500) { _ in self.here(after) }
        XCTAssertEqual(after.log.sorted(), ["Mac", "iPhone"])
    }
    func testAnOldPhotoAndABlockMovedAfterwards() async throws {
        // Kept at ten, moved to 10:15 with the phone unreachable: the phone goes by the old one, and by the new one as soon as it hears.
        let s = try await stage()
        try await s.run(until: 1300) { t in
            if t == -120 { s.picture.blocks[0].span = SyncSpan(start: s.start.addingTimeInterval(900), end: s.start.addingTimeInterval(4500)); try await s.publish() }
            self.here(s)
        }
        XCTAssertEqual(s.log, ["Mac +900 s"], "the word about ten o'clock is worth nothing at a quarter past")
        let old = try Stage(folder: folder.appendingPathComponent("b")); try await old.publish(); await old.wake()
        try await old.run(until: 300) { t in if t <= -240 { self.here(old) }; if t == -240 { old.push = { nil }; try await old.sleep(telling: false) } }
        XCTAssertEqual(old.log, ["iPhone +120 s"], "an old photo delays it; it does not lose it")
    }
    func testWorkingOnTheMacNothingSoundsAnywhere() async throws {
        let s = try await stage(); s.work(true); try await s.run(until: 300) { _ in self.here(s) }
        XCTAssertEqual(s.log, [])
    }
    /// A session puts it off; it does not take it away.
    func testWhenTheSessionEndsItComes() async throws {
        let s = try await stage(); s.work(true); try await s.run(until: 600) { t in self.here(s); if t == 300 { s.work(false) } }
        XCTAssertEqual(s.log, ["Mac +300 s"], "he is at the Mac")
        // He went away with it running; the iPhone knows it when it ends.
        let away = try Stage(folder: folder.appendingPathComponent("b")); try await away.publish(); await away.wake(); away.work(true)
        try await away.run(until: 600) { t in if t <= 0 { self.here(away) }; if t == 300 { away.work(false) } }
        XCTAssertEqual(away.log, ["iPhone +304 s"])
        // A timer until the very hour of the block, and he goes on.
        let past = try Stage(folder: folder.appendingPathComponent("d")); try await past.publish(); await past.wake(); past.work(true, 900)
        try await past.run(until: 1500) { t in self.here(past); if t == 0 { past.work(true) }; if t == 1200 { past.work(false) } }
        XCTAssertEqual(past.log, ["Mac +1200 s"], "the iPhone does not speak while he works")
        // The block is over before.
        let long = try Stage(folder: folder.appendingPathComponent("c")); try await long.publish(); await long.wake(); long.work(true)
        try await long.run(until: 3900) { t in self.here(long); if t == 3660 { long.work(false) } }
        XCTAssertEqual(long.log, [])
    }
    /// Turned off, or left without a banner, since the last time the Mac looked.
    func testTheMacWouldNotShowIt() async throws {
        let s = try await stage(); s.seen = false; try await s.run(until: 300) { _ in self.here(s) }
        XCTAssertEqual(s.log, ["iPhone +4 s"])
    }
    /// A session that ends at any moment of the block, and he gets up around then.
    func testNeverNoneAfterASession() async throws {
        var seed: UInt64 = 11
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for story in 0..<60 {
            let s = try await other("w\(story)"), ends = TimeInterval(roll(3500)), leaves = ends + TimeInterval(roll(240) - 120); s.push = { TimeInterval(1 + roll(20)) }; s.work(true)
            try await s.run(until: 3700) { t in if t <= leaves { self.here(s) }; if t == ends { s.work(false) } }
            XCTAssertTrue(s.sawIt || s.log.contains { $0.hasPrefix("iPhone") }, "\(story), \(ends): \(s.log)"); XCTAssertLessThanOrEqual(s.log.filter { $0.hasPrefix("iPhone") }.count, 1, "\(story): \(s.log)")
        }
    }
    /// Any mixture of leaving, sleeping, silence and slowness: at least one that he could see, and never two in the same device.
    func testNeverNone() async throws {
        var seed: UInt64 = 7
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for story in 0..<150 {
            let s = try Stage(folder: folder.appendingPathComponent("s\(story)")); try await s.publish(); await s.wake()
            let leaves = TimeInterval(roll(500) - 400), sleeps = roll(2) == 0 ? TimeInterval(roll(400) - 300) : 9999, tells = roll(2) == 0, cut = roll(3) == 0 ? TimeInterval(roll(600) - 400) : 9999
            s.push = { roll(3) == 0 ? nil : TimeInterval(roll(200)) }
            try await s.run(until: 400) { t in if t <= leaves { self.here(s) }; if t == cut { s.net = false }; if t == sleeps { try await s.sleep(telling: tells) } }
            XCTAssertTrue(s.sawIt || s.log.contains { $0.hasPrefix("iPhone") }, "\(story): \(s.log)"); XCTAssertLessThanOrEqual(s.log.filter { $0.hasPrefix("iPhone") }.count, 1, "\(story)"); XCTAssertLessThanOrEqual(s.log.filter { $0.hasPrefix("Mac") }.count, 1, "\(story)")
        }
    }
}
