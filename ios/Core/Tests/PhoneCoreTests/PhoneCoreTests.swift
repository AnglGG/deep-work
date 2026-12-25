import XCTest
import DayDomain
@testable import PhoneCore

final class PhoneCoreTests: XCTestCase {
    var calendar = Calendar(identifier: .gregorian)
    var today = Day(year: 2026, month: 12, day: 21)
    override func setUp() { calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!; calendar.locale = Locale(identifier: "es_ES") }
    func at(_ h: Double, _ plus: Int = 0) -> Date { today.adding(plus, calendar).at(minutes: Int((h * 60).rounded()), calendar) }
    var now: Date { at(11.7) }
    var sample: Agenda { .sample(now: now, calendar) }
    func hours(_ a: Agenda, _ id: String) -> [Double]? { a.block(id).map { [DayColor.hour(of: $0.start, calendar: calendar), DayColor.hour(of: $0.end, calendar: calendar)] } }
    func read(_ text: String) -> Understanding { CaptureParserReader().read(text, now: now, calendar: calendar, projects: ["Tienda"]) }

    /// 62 points an hour, 10 above midnight.
    func testADayOpensWithNothingCutAndNowInSight() {
        func edge(_ wanted: CGFloat, _ blocks: [(Double, Double)], most: CGFloat = 175) -> CGFloat { EdgeRule.whole(wanted, things: blocks.map { (CGFloat($0.0) * 62 + 10, CGFloat($0.1) * 62 + 10) }, most: most) }
        XCTAssertEqual(edge(500, []), 500)
        XCTAssertEqual(edge(500, [(7.5, 9)]), 457, "Cut in two: the day opens a little higher")
        XCTAssertEqual(edge(449, [(0, 8)]), 449, "It began at midnight: now stays in sight")
        XCTAssertEqual(edge(449, [(0, 4), (4, 8)]), 449, "Nor one after another from midnight")
        XCTAssertEqual(edge(30, [(0, 2)]), 0, "Near midnight it opens at its start")
        XCTAssertEqual(edge(500, [(7.5, 9)], most: 40), 500, "Placing a block, hardly any room to move")
        XCTAssertEqual(edge(440, [(6.5, 7), (7.25, 8)]), 444, "Not four points of the one before")
    }

    /// Left undone, what a block had is for today; one that repeats keeps its day, that Todoist would refuse to change.
    func testWhatRepeatsKeepsItsDayWhenItsBlockEnds() {
        let later = today.adding(3, calendar); var a = Agenda(tasks: [TaskEntry(id: "basura", title: "Sacar la basura", due: later, repeats: true), TaskEntry(id: "pan", title: "Comprar pan", due: later)], blocks: [Block(id: "casa", title: "Casa", start: at(11), end: at(13), tasks: ["basura", "pan"])])
        func days(_ a: Agenda) -> [Day?] { ["basura", "pan"].map { a.task($0)?.due } }
        var back = a; back.sendToList("casa", due: today); XCTAssertEqual(days(back), [later, today])
        a.start("casa", now: now, calendar); a.finish(now: at(12.5), calendar); XCTAssertEqual(days(a), [later, today])
    }
    func testShortBlocksMakeTheHoursTaller() {
        XCTAssertEqual(HourScale.points(for: []), 62); XCTAssertEqual(HourScale.points(for: [3600, 7200]), 62, "An hour is read as it is")
        XCTAssertEqual(HourScale.points(for: [2700]), 56 / 0.75, accuracy: 0.01); XCTAssertEqual(HourScale.points(for: [3600, 1800]), 108); XCTAssertEqual(HourScale.points(for: [900]), 108); XCTAssertEqual(HourScale.points(for: [60, 3600]), 62, "A minute is an accident")
    }
    func testReturnEndsATaskWhereverTheCursorIs() {
        func read(_ old: String, _ new: String) -> [String?] { let r = ReturnKey.read(old, new); return [r.ended, r.rest] }
        XCTAssertEqual(read("Llamar", "Llamar\n"), ["Llamar", ""])
        XCTAssertEqual(read("Llamar", "Ll\namar"), ["Llamar", ""], "The cursor in the middle")
        XCTAssertEqual(read("", "\n"), ["", ""], "Nothing written: nothing to add")
        XCTAssertEqual(read("Llamar", "Llamar\nC"), ["Llamar", "C"], "The next one already begun")
        XCTAssertEqual(read("Llamar al bamco", "Llamar al banco\n"), ["Llamar al banco", ""], "Corrected with it")
        XCTAssertEqual(read("", "Pan\nLeche\n"), [nil, "Pan Leche"], "Pasted")
        XCTAssertEqual(read("", "Comprar pan\n"), ["Comprar pan", ""], "All at once, on a slow phone")
        XCTAssertEqual(read("Pagar luz", "Pagar \n"), ["Pagar luz", ""], "With a word selected")
        XCTAssertEqual(read("Pagar luz", "\n"), ["Pagar luz", ""], "With all of it selected")
        XCTAssertEqual(read("Lla", "Llam"), [nil, "Llam"])
    }

    // MARK: Order

    /// The order and the rule are `TasksDomain`'s, with their own checks: here, that the phone feeds them well.
    func testListOrderAndFirstThing() {
        XCTAssertEqual(sample.pending(at: now).map(\.id), ["f", "b", "a", "c", "d", "i", "k2", "k3", "g", "h", "e"])
        var a = sample
        a.setPriority("e", 1)
        XCTAssertEqual(a.pending(at: now).first?.id, "e", "higher priority comes first even without a date")
        XCTAssertEqual(a.first(now: now, calendar)?.why, "Lo primero, era para el viernes")
        a.place("f", in: DateInterval(start: at(13), end: at(14)))
        XCTAssertEqual(a.first(now: now, calendar)?.task.id, "b", "never one that is already in a block")
    }
    func testTaskInABlockStaysInTheListUntilDone() {
        var a = sample
        a.place("b", in: DateInterval(start: at(13), end: at(14)))
        XCTAssertTrue(a.pending(at: now).contains { $0.id == "b" }, "putting a task in a block keeps it in the list")
        XCTAssertTrue(a.pending(at: at(14)).contains { $0.id == "b" })
        a.complete("b", true)
        XCTAssertFalse(a.pending(at: now).contains { $0.id == "b" }, "it only leaves when completed")
    }
    func testNotices() {
        XCTAssertEqual(sample.notices(on: today, now: now, calendar).map(\.detail), ["23:59", "en 3 días", "para hoy"])
        XCTAssertEqual(sample.notices(on: today.adding(3, calendar), now: now, calendar).map(\.detail), ["", ""])
    }

    // MARK: Gaps

    func testPlacingWalksTheGaps() {
        var a = sample, after = now, starts: [Double] = []
        for id in ["f", "b", "a", "c", "d", "i"] {
            guard let slot = DayGaps.place(in: a.gaps(on: today, now: now, calendar), after: after) else { break }
            a.place(id, in: slot); after = slot.end; starts.append(DayColor.hour(of: slot.start, calendar: calendar))
        }
        XCTAssertEqual(starts, [13, 15, 17, 18, 20.5, 22.75])
        XCTAssertTrue(a.gaps(on: today, now: now, calendar).isEmpty)
        XCTAssertTrue(a.gaps(on: today.adding(-1, calendar), now: now, calendar).isEmpty)
        XCTAssertEqual(DayColumns.assign(a.slots(on: today, now: now, calendar)).values.map(\.of).max(), 1)
    }
    func testFutureDayStartsAtNine() {
        XCTAssertEqual(Agenda().gaps(on: today.adding(1, calendar), now: now, calendar), [DateInterval(start: at(9, 1), end: at(0, 2))])
    }

    // MARK: Moving

    func testMovePushesAndUndoRestores() {
        let before = sample; var a = before
        XCTAssertEqual(a.move("danza", to: at(16.75), now: now, calendar), 1)
        XCTAssertEqual(hours(a, "danza"), [16.75, 18.25]); XCTAssertEqual(hours(a, "gestor"), [18.25, 18.75]); XCTAssertEqual(hours(a, "futbol"), [19, 20.5])
        let undo = AgendaUndo(before: before, after: a)
        a.tasks.insert(TaskEntry(id: "siri", title: "Dicho entre medias"), at: 0)
        undo.apply(to: &a)
        XCTAssertEqual(a.blocks, before.blocks)
        XCTAssertEqual(a.tasks.map(\.id), ["siri"] + before.tasks.map(\.id), "undo keeps what was written meanwhile")
    }
    /// The rule is `DayGaps.later`, with its own checks: here, that the phone feeds it well, moves only that and can go back.
    func testAMissedBlockGoesWhereItsButtonSaid() {
        let late = at(18.2), before = Agenda(tasks: [TaskEntry(id: "t", title: "T", due: today), TaskEntry(id: "u", title: "U", due: today.adding(5, calendar)), TaskEntry(id: "w", title: "W", due: today, repeats: true)], blocks: [
            Block(id: "x", title: "X", start: at(8), end: at(9)), Block(id: "largo", title: "Largo", start: at(9), end: at(13), tasks: ["t", "u", "w"]), Block(id: "hecho", title: "H", start: at(13), end: at(14), work: Work(start: at(13), end: at(14))),
            Block(id: "a", title: "A", start: at(20), end: at(21)), Block(id: "b", title: "B", start: at(20.5), end: at(22)), Block(id: "r", title: "R", start: at(18), end: at(18.9), isEvent: true)])
        var a = before
        func says(_ id: String) -> String? { a.later(a.block(id)!, now: late, calendar).map { Spanish.move(a.block(id)!, to: $0, now: late, calendar, whole: true) } }
        XCTAssertEqual(says("x"), "Mover a 19:00"); XCTAssertEqual(says("largo"), "Mover a mañana a las 9:00")
        a.complete("t", true); XCTAssertNotNil(says("largo")); a.complete("u", true); a.complete("w", true); XCTAssertNil(says("largo"), "all of it done"); a = before
        XCTAssertNil(says("hecho")); XCTAssertNil(says("a")); XCTAssertNil(says("r"))
        a.blocks[0].join = URL(string: "https://meet.example.com/x"); XCTAssertNil(says("x"), "a call has somebody waiting in it"); a = before
        XCTAssertTrue(a.moveLater("x", to: at(19), now: late.addingTimeInterval(30), calendar))
        XCTAssertEqual(hours(a, "x"), [19, 20]); XCTAssertEqual(a.blocks.filter { $0.id != "x" }, before.blocks.filter { $0.id != "x" }, "nobody else moves")
        XCTAssertTrue(a.moveLater("largo", to: at(9, 1), now: late, calendar))
        XCTAssertEqual(a.block("largo")!.end, at(13, 1)); XCTAssertEqual(["t", "u", "w"].map { a.task($0)?.due }, [today.adding(1, calendar), today.adding(5, calendar), today], "one that repeats stays: Todoist would refuse all of it")
        let undo = AgendaUndo(before: before, after: a); var changed = a; changed.blocks[1].end = at(12, 1); undo.apply(to: &changed)
        XCTAssertEqual(changed.block("x"), before.block("x")); XCTAssertEqual(hours(changed, "largo"), [9, 12]); XCTAssertEqual(changed.task("t")?.due, today.adding(1, calendar), "with the block that stays")
        XCTAssertNil(undo.apply(to: &a)); XCTAssertEqual(a, before)
        a.blocks.append(Block(id: "nueva", title: "N", start: at(19), end: at(19.25), isEvent: true)); let taken = a
        XCTAssertFalse(a.moveLater("x", to: at(19), now: late, calendar)); XCTAssertEqual(a, taken, "never to an hour it did not say")
    }
    func testToAnotherDay() {
        let tasks = [TaskEntry(id: "t", title: "T", due: today), TaskEntry(id: "u", title: "U", due: today.adding(5, calendar)), TaskEntry(id: "v", title: "V", due: today, done: true)]
        func own(_ id: String, _ from: Date, _ to: Date) -> Block { Block(id: id, title: id.uppercased(), start: from, end: to) }
        var x = own("x", at(15.5), at(17)); x.tasks = ["t", "u", "v"]
        let before = Agenda(tasks: tasks, blocks: [x, own("y", at(16, 1), at(17, 1)), own("z", at(22.5, 1), at(24, 1)), Block(id: "r", title: "R", start: at(18, 2), end: at(20, 2), isEvent: true)])
        var a = before
        func says(_ id: String) -> String? { a.tomorrow(a.block(id)!, now: now, calendar).map { Spanish.tomorrow($0, calendar) } }
        XCTAssertEqual(says("x"), "Mañana a la misma hora"); XCTAssertNil(says("y"), "only from today or before"); XCTAssertNil(says("r"))
        XCTAssertEqual(a.move("x", to: at(15.5, 1), now: now, calendar), 1, "it pushes the ones of that day")
        XCTAssertEqual(a.block("x")?.start, at(15.5, 1)); XCTAssertEqual(a.block("x")?.end, at(17, 1)); XCTAssertEqual(hours(a, "y"), [17, 18])
        XCTAssertEqual(a.taken("x", since: before, now: now, calendar), "Mañana a las 15:30. Y pasa a las 17:00")
        XCTAssertEqual(["t", "u", "v"].map { a.task($0)?.due }, [today.adding(1, calendar), today.adding(5, calendar), today], "only what was due its day, and open")
        AgendaUndo(before: before, after: a).apply(to: &a); XCTAssertEqual(a, before)
        // From its sheet, with another length; and where it does not fit, nothing changes.
        var plan = a.plan(for: a.block("x")!); plan.start = at(17.5, 2); plan.length = 3600
        XCTAssertNotNil(a.save(plan, now: now, calendar)); XCTAssertEqual(a.block("x")?.start, at(20, 2)); XCTAssertEqual(a.block("x")?.end, at(21, 2)); XCTAssertEqual(a.task("t")?.due, today.adding(2, calendar))
        XCTAssertEqual(a.taken("x", since: before, now: now, calendar), "El miércoles a las 20:00, X"); XCTAssertNil(before.taken("x", since: before, now: now, calendar))
        // Another day chosen, and «Empezar»: it begins now, and that day is never touched.
        a = before; plan.start = at(16, 1); XCTAssertNotNil(a.save(plan, starting: true, now: now, calendar)); a.start("x", now: now, calendar)
        XCTAssertEqual(hours(a, "x"), [11.7, 12.7]); XCTAssertEqual(hours(a, "y"), [16, 17]); XCTAssertEqual(a.task("t")?.due, today)
        a = before; plan.start = at(23.5, 1); XCTAssertNil(a.save(plan, now: now, calendar)); XCTAssertEqual(a, before)
        a.blocks.append(Block(id: "m", title: "M", start: at(15, 1), end: at(16, 1), isEvent: true)); XCTAssertEqual(says("x"), "Mañana a las 16:00", "it says where it lands")
        a.blocks.append(Block(id: "todo", title: "T", start: at(15, 1), end: at(24, 1), isEvent: true)); XCTAssertNil(says("x"), "no room: it is not offered to say no")
        // Gone by: with room today both are there, one for each day; without it, only the button, though it says another hour.
        a = before; XCTAssertEqual(a.later(x, now: at(17.75), calendar), at(17.75)); XCTAssertNotNil(a.tomorrow(x, now: at(17.75), calendar))
        a.blocks.append(Block(id: "tarde", title: "T", start: at(17.5), end: at(24), isEvent: true))
        XCTAssertEqual(a.later(x, now: at(17.75), calendar), at(17, 1)); XCTAssertNil(a.tomorrow(x, now: at(17.75), calendar), "«Mover a mañana» is there already")
    }
    /// Found by the stories: the app closed when a block started late came over an earlier one of the file with no room after it.
    func testStartingLateWithTheDayFullDoesNotCrash() {
        var a = Agenda(blocks: [Block(id: "b", title: "B", start: at(23), end: at(23.75)), Block(id: "a", title: "A", start: at(20), end: at(21.5))])
        let before = a; a.start("a", now: at(22.25), calendar)
        XCTAssertEqual(a.running(at: at(22.25))?.id, "a"); XCTAssertEqual(hours(a, "b"), [23, 23.75]); XCTAssertEqual(a.pushed(since: before, by: "a", calendar), "B no cabe y se queda a las 23:00")
        XCTAssertEqual(hours(a, "a"), [22.25, 23.75])
    }
    /// Found by the stories: «+15 min» during a meeting the block went over ended it where the meeting began.
    func testStretchingOverAMeetingKeepsWhatWasWorked() {
        var a = Agenda(blocks: [Block(id: "x", title: "X", start: at(9), end: at(10.5), work: Work(start: at(9))), Block(id: "r", title: "R", start: at(10), end: at(11), isEvent: true)])
        a.resize("x", to: at(10.75), now: at(10.25), calendar)
        XCTAssertEqual(hours(a, "x"), [9, 10.75]); XCTAssertEqual(a.running(at: at(10.25))?.id, "x"); XCTAssertEqual(a.block("x")!.workedTime(at: at(10.25)), 4500)
    }
    func testSentToTheListItsTasksGo() {
        let open = TaskEntry(id: "o", title: "Página", project: "Tienda")
        var a = Agenda(tasks: [open], blocks: [Block(id: "y", title: "Conectar pagos", start: at(22), end: at(23), tasks: ["o"])])
        a.sendToList("y", due: nil); XCTAssertEqual(a.tasks.map(\.title), ["Página"]); XCTAssertNil(a.block("y"))
    }
    /// The notice of an old change stays on screen while other things are touched.
    func testUndoingAnEndDoesNotLeaveTwoRunning() {
        var a = sample
        let before = a; a.finish(now: now, calendar); let undo = AgendaUndo(before: before, after: a)
        a.start("danza", now: now, calendar); undo.apply(to: &a)
        XCTAssertEqual(a.blocks.filter { $0.work != nil && $0.work!.end == nil }.map(\.id), ["danza"])
        XCTAssertEqual(a.block("pagos")?.phase(at: now), .done, "what it had worked stays")
    }
    func testUndoingAMoveToTheListDoesNotRepeatIt() {
        var a = sample
        let before = a; a.sendToList("danza", due: today); let undo = AgendaUndo(before: before, after: a)
        a.setPriority("t-danza", 1); undo.apply(to: &a)
        XCTAssertEqual(a.task("t-danza")?.priority, 1); XCTAssertNil(a.block("danza"), "it is not in the day and in the list at once")
    }
    /// Only he takes a block out of the calendar.
    func testWhatNoLongerFitsStaysAndIsSaid() {
        let before = sample; var a = before
        XCTAssertEqual(a.move("danza", to: at(22), now: now, calendar), 0)
        XCTAssertEqual(hours(a, "arte"), hours(before, "arte")); XCTAssertEqual(a.tasks, before.tasks)
        XCTAssertEqual(a.pushed(since: before, by: "danza", calendar)?.contains("no cabe y se queda a las"), true)
        AgendaUndo(before: before, after: a).apply(to: &a)
        XCTAssertEqual(a, before)
    }
    func testNeverBeforeNowNorOverWorked() {
        var a = sample
        a.move("gestor", to: at(8), now: now, calendar)
        XCTAssertEqual(hours(a, "gestor"), [13, 13.5])
        XCTAssertNil(a.move("bd", to: at(16), now: now, calendar)); XCTAssertNil(a.move("comer", to: at(16), now: now, calendar))
        XCTAssertNil(a.move("pagos", to: at(16), now: now, calendar))
    }
    func testStretchRunningStopsAtMeeting() {
        var a = sample
        a.resize("pagos", to: at(16), now: now, calendar); XCTAssertEqual(hours(a, "pagos"), [10, 14])
        a.resize("pagos", to: at(10.5), now: now, calendar); XCTAssertEqual(a.block("pagos")!.end, now.addingTimeInterval(300))
    }

    // MARK: Measuring

    func testPhases() {
        let a = sample
        XCTAssertEqual(["bd", "daily", "pagos", "danza"].map { a.block($0)!.phase(at: now) }, [.done, .event, .running, .planned])
        XCTAssertEqual(a.block("danza")!.phase(at: at(16)), .due); XCTAssertEqual(a.block("danza")!.phase(at: at(17)), .missed)
        XCTAssertEqual(a.block("pagos")!.phase(at: at(13)), .done, "it closes by itself at its end")
    }
    func testPauseFreezesAndPushesTheEnd() {
        var a = sample
        a.pause(now: at(12), calendar)
        XCTAssertEqual(a.block("pagos")!.phase(at: at(12.5)), .paused)
        XCTAssertEqual(a.block("pagos")!.remaining(at: at(12.5)), 3600)
        a.resume(now: at(12.5), calendar)
        XCTAssertEqual(hours(a, "pagos"), [10, 13.5]); XCTAssertEqual(a.block("pagos")!.remaining(at: at(12.5)), 3600)
        XCTAssertEqual(a.block("pagos")!.workedTime(at: at(13)), 2.5 * 3600)
        a.finish(now: at(13), calendar)
        XCTAssertEqual(a.block("pagos")!.workedTime(at: at(20)), 2.5 * 3600)
        XCTAssertEqual(a.block("pagos")!.worked(at: at(20)).count, 2)
    }
    func testPausedOvernightEndsWhenPaused() {
        var a = sample
        a.pause(now: at(12), calendar); a.settle(now: at(9, 1), calendar)
        XCTAssertEqual(hours(a, "pagos"), [10, 12]); XCTAssertNil(a.running(at: at(9, 1)))
    }
    func testFinishSendsWhatIsLeftToToday() {
        var a = sample
        XCTAssertEqual(a.finish(now: now, calendar)?.workedTime(at: now), 1.7 * 3600)
        XCTAssertEqual(a.pending(at: now).filter { $0.id.hasPrefix("k") }.map(\.due), [today, today])
        a.place("b", in: DateInterval(start: at(13), end: at(14)))
        let id = a.blocks.last!.id
        a.start(id, now: at(13), calendar); a.finish(now: at(13.5), calendar)
        XCTAssertEqual(a.task("b")?.done, true, "a block of one task finishes the task")
    }
    func testStartingEndsTheOther() {
        var a = sample
        a.start("danza", now: now, calendar)
        XCTAssertEqual(a.block("pagos")!.phase(at: now), .done); XCTAssertEqual(a.running(at: now)?.id, "danza")
        XCTAssertEqual(hours(a, "danza"), [11.7, 13.2])
    }
    func testStartNextToAMeetingStillRuns() {
        var a = Agenda(blocks: [Block(id: "x", title: "X", start: at(16), end: at(17)), Block(id: "r", title: "R", start: at(12), end: at(13), isEvent: true)])
        a.start("x", now: at(12), calendar)
        XCTAssertEqual(a.block("x")!.phase(at: at(12)), .running); XCTAssertEqual(a.block("x")!.remaining(at: at(12)), 3600)
    }
    func testDidIt() {
        var a = Agenda(tasks: [TaskEntry(id: "t", title: "T")], blocks: [Block(id: "x", title: "T", start: at(9), end: at(10), tasks: ["t"])])
        a.didIt("x")
        XCTAssertEqual(a.block("x")!.phase(at: now), .done); XCTAssertTrue(a.pending(at: now).isEmpty)
    }

    // MARK: Capture

    /// The parser has its own checks: here, only that each thing goes to its place.
    func testReading() {
        XCTAssertEqual(read("comprar pan").target, .list(nil)); XCTAssertEqual(read("comprar pan").title, "Comprar pan")
        XCTAssertEqual(read("Enviar la factura el viernes").target, .list(today.adding(4, calendar)))
        XCTAssertEqual(read("dentista a las 5").target, .calendar(today, minutes: 17 * 60, duration: 60))
        XCTAssertEqual(read("Cumpleaños de Luis el 14 de marzo").target, .remember(Day(year: 2027, month: 3, day: 14)))
        XCTAssertEqual(read("Correos #tienda").project, "Tienda"); XCTAssertEqual(read("   ").target, .nothing)
        let text = "Llamar a Marta mañana a las 10"
        XCTAssertEqual(read(text).title, "Llamar a Marta"); XCTAssertEqual(read(text).parts.map { (text as NSString).substring(with: $0) }.joined(separator: " "), "mañana a las 10")
        XCTAssertNotNil(read("yoga cada martes a las 9:00").notice, "what it cannot keep, it says")
    }
    func testPreviewIsWhatSavingDoes() {
        XCTAssertEqual(sample.preview(read("Enviar la factura el viernes"), now: now, calendar).title, "A la lista, para el viernes")
        let busy = sample.preview(read("Dentista a las 19:30"), now: now, calendar)
        XCTAssertEqual(busy.detail, "20:30 – 21:30. A las 19:30 no cabe"); XCTAssertEqual(busy.tint, .hour(20.5))
        XCTAssertEqual(sample.preview(read("Dentista a las 17:00"), now: now, calendar).detail, "17:00 – 18:00. Llamar al gestor pasa a las 18:00")
        var a = sample
        a.capture(read("Cumpleaños de Luis el 14 de marzo"), now: now, calendar)
        XCTAssertEqual(a.reminders.last?.title, "Cumpleaños de Luis"); XCTAssertEqual(a.reminders.last?.yearly, true)
    }
    func testAlreadyWritten() {
        XCTAssertEqual(sample.similar(to: "factura de la LUZ", now: now), ["Mirar la factura de la luz"])
        XCTAssertEqual(sample.similar(to: "luz", now: now), [])
    }

    // MARK: Links

    func testSharedLink() {
        func link(_ s: String, _ title: String? = "Página") -> SharedLink? { SharedLink(URL(string: s)!, title: title) }
        XCTAssertEqual(link("https://ana:clave@example.com/a?b=1&token=x#c")?.url.absoluteString, "https://example.com/a?b=1#c")
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "mailto:a@b.c", "message:%3Cid@example.com%3E", "https:", "deepwork://apuntar"] { XCTAssertNil(link(bad), bad) }
        XCTAssertEqual(link("https://example.com/a", " \n ")?.title, "example.com"); XCTAssertEqual(link("https://example.com/a", "https://example.com/a")?.title, "example.com")
        XCTAssertEqual(link("https://example.com", "Una\n  página")?.title, "Una página")
    }
    func testSharedText() {
        func piece(_ text: String) -> [String?] { let p = SharedPiece(text: text); return [p.link?.url.absoluteString, p.link?.title, p.text] }
        XCTAssertEqual(piece("Mira esto: https://example.com/a?b=1"), ["https://example.com/a?b=1", "Mira esto", ""])
        XCTAssertEqual(piece("https://example.com/a\nUna receta (de Ana)"), ["https://example.com/a", "Una receta (de Ana)", ""])
        XCTAssertEqual(piece("https://ana:clave@example.com/a"), ["https://example.com/a", "example.com", ""])
        XCTAssertEqual(piece("Comprar pan\n mañana  a las 10"), [nil, nil, "Comprar pan mañana a las 10"], "one line: return saves")
        for text in ["file:///etc/passwd", "escribe a ana@example.com"] { XCTAssertEqual(piece(text), [nil, nil, text]) }
        let page = URL(string: "https://example.com/a")!
        XCTAssertEqual(SharedPiece(url: page, title: "Página", text: "otra https://example.com/b").link, SharedLink(page, title: "Página"))
        XCTAssertEqual(SharedPiece(url: page, text: "Mira https://example.com/a").link?.title, "Mira")
        XCTAssertEqual(SharedPiece(url: URL(string: "file:///a.txt")!, text: "hola").text, "hola"); XCTAssertEqual(SharedPiece(), SharedPiece(text: " "))
    }
    func testCapturingALink() {
        let page = SharedLink(URL(string: "https://example.com/a")!, title: "Reunión del lunes a las 10")
        func write(_ text: String) -> (Agenda, CapturePreview) {
            var a = Agenda()
            let card = a.capture(CaptureParserReader().read(text, link: page, now: now, calendar: calendar, projects: []), now: now, calendar)
            return (a, card)
        }
        XCTAssertEqual(write("").0.tasks.map(\.title), ["Reunión del lunes a las 10"]); XCTAssertNil(write("").0.tasks[0].due, "the page's title is not read for dates")
        XCTAssertEqual(write("mañana").0.tasks.map(\.due), [today.adding(1, calendar)]); XCTAssertEqual(write("mañana").0.tasks[0].title, page?.title)
        XCTAssertEqual(write("Leer esto el viernes").0.tasks[0].title, "Leer esto")
        for text in ["", "mañana", "Leer esto el viernes", "Leer mañana a las 10", "Cumpleaños de Luis el 14 de marzo"] { XCTAssertEqual(write(text).0.tasks.map(\.link), [page?.url], text) }
        let timed = write("mañana a las 10").0
        XCTAssertEqual(timed.blocks.map(\.tasks), [timed.tasks.map(\.id)]); XCTAssertEqual(timed.blocks[0].start, at(10, 1))
        XCTAssertEqual(CaptureParserReader().read("mañana", link: page, now: now, calendar: calendar, projects: []).parts, [NSRange(location: 0, length: 6)])
    }
    func testJoinFromFiveMinutesBefore() {
        let daily = sample.block("daily")!
        XCTAssertEqual([9.4, 9.42, 9.6, 9.99, 10].map { daily.call(at: at($0)) != nil }, [false, true, true, true, false])
        XCTAssertNil(sample.block("comer")!.call(at: at(14.5)))
    }

    // MARK: Notifications

    func testNoticePlan() {
        let plan = NoticePlan.make(sample, now: at(8), calendar).filter { $0.block == nil }
        XCTAssertEqual(plan.first?.id, "hoy-2026-12-21"); XCTAssertEqual(plan.first?.at, NoticePlan.nine(today, calendar))
        let many = Agenda(tasks: (0..<100).map { TaskEntry(title: "\($0)", due: today.adding($0 + 1, calendar)) })
        XCTAssertEqual(NoticePlan.make(many, now: now, calendar).count, 64)
    }
    func testLeapBirthday() {
        let r = Reminder(title: "Cumpleaños de Ana", day: Day(year: 2024, month: 2, day: 29), yearly: true)
        XCTAssertEqual(r.next(from: today, calendar), Day(year: 2027, month: 2, day: 28))
        XCTAssertEqual(r.next(from: Day(year: 2028, month: 1, day: 1), calendar), Day(year: 2028, month: 2, day: 29))
    }

    // MARK: Store

    func testFileStore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), url = folder.appendingPathComponent("agenda.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let seed = sample, store = FileAgendaStore(url: url) { seed }
        XCTAssertEqual(try store.read().blocks, seed.blocks); XCTAssertEqual(try store.read().tasks, seed.tasks)
        _ = try store.update { $0.removeTask("b") }
        XCTAssertNil(try FileAgendaStore(url: url).read().task("b"))
        struct Fail: Error {}
        XCTAssertThrowsError(try store.update { $0.tasks = []; throw Fail() })
        XCTAssertFalse(try store.read().tasks.isEmpty)
        // Two stores on the same file, as the app and Siri.
        let other = FileAgendaStore(url: url), count = try store.read().tasks.count
        DispatchQueue.concurrentPerform(iterations: 40) { i in _ = try? (i % 2 == 0 ? store : other).update { $0.tasks.append(TaskEntry(title: "\(i)")) } }
        XCTAssertEqual(try store.read().tasks.count, count + 40)
        // Unreadable: set aside, not lost.
        try Data("{".utf8).write(to: url)
        XCTAssertTrue(try store.read().tasks.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("ilegible") })
    }

    // MARK: The sheet of a block

    /// Half changed here while the Mac changed it too, perhaps days ago: only what he touched is his.
    func testAHalfWrittenBlockDoesNotUndoWhatTheMacDid() {
        let opened = BlockPlan(id: "x", title: "Estudiar", start: at(12), length: 3600, tasks: ["a", "b"])
        var mine = opened; mine.tasks = ["b", "n"]; mine.fresh = [TaskEntry(id: "n", title: "Nueva")]
        let mac = BlockPlan(id: "x", title: "Repasar", start: at(15), length: 1800, tasks: ["a", "b", "c"])
        var both = mac; both.tasks = ["b", "c", "n"]; both.fresh = mine.fresh
        XCTAssertEqual(mine.over(mac, from: opened), both)
        mine.start = at(13); mine.title = "Leer"; both.start = at(13); both.title = "Leer"; XCTAssertEqual(mine.over(mac, from: opened), both)
        XCTAssertEqual(opened.over(mac, from: opened), mac, "nothing touched, nothing changed")
    }
    /// «Terminar» with something just written in it: what he did is done, and that one is for later.
    func testFinishingDoesNotTickWhatWasJustWritten() {
        var a = Agenda(tasks: [TaskEntry(id: "hecha", title: "Hecha"), TaskEntry(id: "nueva", title: "Nueva")], blocks: [Block(id: "x", title: "X", start: at(10), end: at(12), tasks: ["hecha", "nueva"], work: Work(start: at(10)))])
        a.finish(now: at(11), calendar, written: ["nueva"])
        XCTAssertEqual(a.task("hecha")?.done, true); XCTAssertEqual(a.task("nueva")?.done, false); XCTAssertEqual(a.task("nueva")?.due, today)
        a = Agenda(tasks: [TaskEntry(id: "nueva", title: "Nueva")], blocks: [Block(id: "x", title: "X", start: at(10), end: at(12), tasks: ["nueva"], work: Work(start: at(10)))])
        a.finish(now: at(11), calendar, written: ["nueva"]); XCTAssertEqual(a.task("nueva")?.done, false)
        a = Agenda(tasks: [TaskEntry(id: "hecha", title: "Hecha"), TaskEntry(id: "nueva", title: "Nueva")], blocks: [Block(id: "x", title: "X", start: at(8), end: at(9), tasks: ["hecha", "nueva"])])
        a.didIt("x", written: ["nueva"]); XCTAssertEqual(a.task("hecha")?.done, true); XCTAssertEqual(a.task("nueva")?.done, false)
    }

    // MARK: Drawing

    /// A quarter of an hour is touched further than it is drawn, but not over the block beside it: its lower edge is still the one that is stretched.
    func testALowBlockTakesNoTouchFromAnother() {
        let quarter: ClosedRange<CGFloat> = 100...124
        var room = TouchRoom.free(quarter, among: []); XCTAssertEqual(room.up, .infinity); XCTAssertEqual(room.down, .infinity)
        room = TouchRoom.free(quarter, among: [40...97, 127...151, 200...300]); XCTAssertEqual(room.up, 3); XCTAssertEqual(room.down, 3)
        room = TouchRoom.free(quarter, among: [20...60, 90...110]); XCTAssertEqual(room.up, 0, "over it already"); XCTAssertEqual(room.down, .infinity)
    }

    /// Colour never says more than what was worked: the place of the name fills once the time gone by takes all of it, not before.
    func testColourIsTimeGoneBy() {
        XCTAssertFalse(LevelText.fills(head: 92, level: 0)); XCTAssertFalse(LevelText.fills(head: 92, level: 91.5))
        XCTAssertTrue(LevelText.fills(head: 92, level: 92)); XCTAssertTrue(LevelText.fills(head: 92, level: 140))
    }

    /// Every height from half an hour to four, at every point of the level: no line cut, none over another nor out of the block, and the
    /// level hardly moves.
    func testLevelNeverCutsText() {
        func check(_ columns: [LevelText.Column], _ height: Double, most: Double, _ what: String) {
            for level in stride(from: 0.0, through: height, by: 0.5) {
                let (drawn, offsets) = LevelText.settle(level: level, columns)
                XCTAssertLessThanOrEqual(abs(drawn - level), most, "\(what), \(height): the level at \(level) goes to \(drawn)")
                for (column, moved) in zip(columns, offsets) {
                    var last = 0.0
                    for (line, d) in zip(column.lines, moved) {
                        let top = line.top + d
                        XCTAssertFalse(drawn > top + 0.01 && drawn < top + line.height - 0.01, "\(what), \(height): level \(drawn) cuts \(line)")
                        XCTAssertGreaterThanOrEqual(top, last - 0.01, "\(what), \(height): one line over another at \(level)"); last = top + line.height
                    }
                    XCTAssertLessThanOrEqual(last, column.room, "\(what), \(height): out of its room at \(level)")
                }
            }
        }
        for height in stride(from: 29.0, through: 33, by: 1) { check([.init([((height - 19) / 2, 19)], room: height)], height, most: 7, "half an hour") }
        for height in stride(from: 34.0, through: 47, by: 1) { check([.init([(11.5, 19)], room: height)], height, most: 4, "half an hour in a taller day, and three quarters") }
        for height in stride(from: 58.0, through: 96, by: 1) { check([.init([(11.5, 19), (33, 16)], room: height)], height, most: 1, "an hour") }
        // Under its head, 92 points of its own, the tasks: never over it.
        for height in stride(from: 150.0, through: 320, by: 1) {
            let rows = (0..<max(0, min(4, Int((height - 102) / 34)))).map { (99 + 34 * Double($0), 24.0) }
            for level in stride(from: 92.0, through: height, by: 0.5) {
                let (drawn, offsets) = LevelText.settle(level: level, [.init(rows, room: height)])
                for (line, d) in zip(rows, offsets[0]) { let top = line.0 + d; XCTAssertGreaterThanOrEqual(top, 86, "over its head at \(level)"); XCTAssertFalse(drawn > top + 0.01 && drawn < top + 23.99, "\(height): level \(drawn) cuts \(line)") }
            }
        }
        for height in stride(from: 97.0, through: 260, by: 1) {
            for steps in 0...max(0, min(4, Int((height - 67) / 34))) where height > 150 || steps == 0 {
                check([.init([(11.5, 19), (33, 16)] + (0..<steps).map { (59 + 34 * Double($0) + 5, 24) }, room: height), .init([(15, 27)], room: height - 54)], height, most: 7, "\(steps) tasks")
            }
        }
    }
    func testColumns() {
        let c = DayColumns.assign([DaySlot(id: "a", start: at(9), end: at(11)), DaySlot(id: "b", start: at(10), end: at(12)), DaySlot(id: "c", start: at(12), end: at(13))])
        XCTAssertEqual(c["a"], .init(column: 0, of: 2)); XCTAssertEqual(c["b"], .init(column: 1, of: 2)); XCTAssertEqual(c["c"], .init(column: 0, of: 1))
    }
    func testTexts() {
        XCTAssertEqual([-10, -3, -1, 0, 1, 3, 14].map { Spanish.due(today.adding($0, calendar), today: today, calendar) }, ["del 11 dic", "del viernes", "de ayer", "hoy", "mañana", "jueves", "4 ene"])
        XCTAssertEqual(Spanish.duration(4500), "1 h 15"); XCTAssertEqual(Spanish.duration(1800), "30 min")
    }
}

extension Agenda {
    mutating func place(_ id: String, in slot: DateInterval) { _ = save(BlockPlan(start: slot.start, length: slot.duration, tasks: [id]), now: slot.start, { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }()) }
}
