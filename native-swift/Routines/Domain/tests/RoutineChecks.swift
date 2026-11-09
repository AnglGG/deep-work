import Foundation
@testable import RoutinesDomain

func routineChecks(_ checks: Checks, _ directory: URL) throws {
    try? FileManager.default.removeItem(at: directory)
    let madrid = calendar("Europe/Madrid")
    // 2026-11-09 is a Monday.
    let store = RoutineStore(directory: directory, calendar: madrid); try store.load()
    try checks.check("missing file is an empty list", store.routines.isEmpty)
    let gym = try store.add(RoutineDraft(title: " gimnasio ", recurrence: .daily, startMinutes: 8 * 60, durationMinutes: 60, firstDay: "2026-11-09")).routine
    let read = try store.add(RoutineDraft(title: "leer", recurrence: .weekdays([1, 3]), startMinutes: 21 * 60, durationMinutes: 30, firstDay: "2026-11-09")).routine
    let plants = try store.add(RoutineDraft(title: "regar", recurrence: .everyDays(3), startMinutes: 19 * 60, durationMinutes: 10, firstDay: "2026-11-10")).routine
    try checks.check("title trimmed", gym.title == "gimnasio")

    let week = store.occurrences(from: instant("2026-11-08T23:00:00Z"), to: instant("2026-11-15T23:00:00Z"))
    func days(_ id: String) -> [String] { week.filter { $0.routineID == id }.map(\.day) }
    try checks.check("daily covers every day from its first day", days(gym.id) == ["2026-11-09", "2026-11-10", "2026-11-11", "2026-11-12", "2026-11-13", "2026-11-14", "2026-11-15"])
    try checks.check("weekdays: Monday and Wednesday only", days(read.id) == ["2026-11-09", "2026-11-11"])
    try checks.check("every 3 days counts from its first day", days(plants.id) == ["2026-11-10", "2026-11-13"])
    try checks.check("nothing before the first day", store.occurrences(from: instant("2026-11-01T00:00:00Z"), to: instant("2026-11-08T23:00:00Z")).isEmpty)
    let monday = week.filter { $0.day == "2026-11-09" }
    try checks.check("occurrences ordered by start", monday.map(\.title) == ["gimnasio", "leer"])
    try checks.check("local wall time in Madrid", monday[0].start == instant("2026-11-09T07:00:00Z") && monday[0].end == instant("2026-11-09T08:00:00Z"))

    // Checks, streak and undo.
    let today = instant("2026-11-12T10:00:00Z")
    try checks.check("no checks, no streak", store.streak(id: gym.id, today: today) == 0)
    for day in ["2026-11-09", "2026-11-10", "2026-11-11"] { try store.toggle(id: gym.id, day: day) }
    try checks.check("unchecked today does not break a streak", store.streak(id: gym.id, today: today) == 3)
    let check = try store.toggle(id: gym.id, day: "2026-11-12")
    try checks.check("today counts once checked", store.streak(id: gym.id, today: today) == 4)
    try store.undo(check)
    try checks.check("undo unchecks", store.streak(id: gym.id, today: today) == 3 && !store.routines[0].doneDays.contains("2026-11-12"))
    let uncheck = try store.toggle(id: gym.id, day: "2026-11-10")
    try checks.check("a missed scheduled day breaks the streak", store.streak(id: gym.id, today: today) == 1)
    try store.undo(uncheck)
    try checks.check("undo of an uncheck checks again", store.streak(id: gym.id, today: today) == 3)
    try store.toggle(id: read.id, day: "2026-11-09"); try store.toggle(id: read.id, day: "2026-11-11")
    try checks.check("days without schedule are skipped by the streak", store.streak(id: read.id, today: instant("2026-11-14T10:00:00Z")) == 2)
    var refused = false
    do { try store.toggle(id: read.id, day: "2026-11-10") } catch RoutineError.notScheduled { refused = true }
    try checks.check("cannot check a day without an occurrence", refused)
    try checks.check("week occurrence carries its check", store.occurrences(from: instant("2026-11-08T23:00:00Z"), to: instant("2026-11-09T23:00:00Z")).allSatisfy(\.done))

    // Restart: a new store over the same directory.
    let reopened = RoutineStore(directory: directory, calendar: madrid); try reopened.load()
    try checks.check("survives restart with checks and streak", reopened.routines == store.routines && reopened.streak(id: gym.id, today: today) == 3)
    let removal = try reopened.remove(id: read.id)
    try checks.check("remove drops the routine", reopened.routines.map(\.id) == [gym.id, plants.id])
    try reopened.undo(removal)
    try checks.check("undo of a removal restores its place and checks", reopened.routines.map(\.id) == [gym.id, read.id, plants.id] && reopened.routines[1].doneDays.count == 2)
    let created = try reopened.add(RoutineDraft(title: "meditar", recurrence: .daily, startMinutes: 7 * 60, durationMinutes: 10, firstDay: "2026-11-12"))
    try reopened.undo(created.undo)
    let third = RoutineStore(directory: directory, calendar: madrid); try third.load()
    try checks.check("undo of a creation is saved", third.routines.count == 3 && !third.routines.contains { $0.title == "meditar" })

    // Invalid drafts and a damaged file.
    var invalid = 0
    for draft in [RoutineDraft(title: " ", recurrence: .daily, startMinutes: 0, durationMinutes: 10, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .daily, startMinutes: 1440, durationMinutes: 10, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .daily, startMinutes: 0, durationMinutes: 0, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .weekdays([]), startMinutes: 0, durationMinutes: 10, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .weekdays([8]), startMinutes: 0, durationMinutes: 10, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .everyDays(0), startMinutes: 0, durationMinutes: 10, firstDay: "2026-11-09"),
                  RoutineDraft(title: "x", recurrence: .daily, startMinutes: 0, durationMinutes: 10, firstDay: "2026-02-30")] {
        do { try third.add(draft) } catch RoutineError.invalid { invalid += 1 }
    }
    try checks.check("invalid drafts are refused and not saved", invalid == 7 && third.routines.count == 3)
    let damagedDirectory = directory.appendingPathComponent("damaged")
    try FileManager.default.createDirectory(at: damagedDirectory, withIntermediateDirectories: true)
    try Data("{".utf8).write(to: damagedDirectory.appendingPathComponent("routines.json"))
    var damaged = false
    do { try RoutineStore(directory: damagedDirectory, calendar: madrid).load() } catch { damaged = true }
    try checks.check("a damaged file throws instead of being replaced", damaged && (try? Data(contentsOf: damagedDirectory.appendingPathComponent("routines.json"))) == Data("{".utf8))
    let blocked = RoutineStore(directory: directory.appendingPathComponent("blocked"), calendar: madrid)
    try Data().write(to: directory.appendingPathComponent("blocked"))
    var failed = false
    do { try blocked.add(RoutineDraft(title: "x", recurrence: .daily, startMinutes: 0, durationMinutes: 10, firstDay: "2026-11-09")) } catch { failed = true }
    try checks.check("a failed write leaves memory unchanged", failed && blocked.routines.isEmpty)

    // Daylight saving, midnight and time zones.
    let dst = RoutineStore(directory: directory.appendingPathComponent("dst"), calendar: madrid)
    try dst.add(RoutineDraft(title: "noche", recurrence: .daily, startMinutes: 2 * 60 + 30, durationMinutes: 30, firstDay: "2026-03-28"))
    let spring = dst.occurrences(from: instant("2026-03-28T23:00:00Z"), to: instant("2026-03-29T22:00:00Z"))
    try checks.check("skipped 2:30 moves to the next existing time", spring.count == 1 && madrid.component(.hour, from: spring[0].start) == 3)
    let autumn = dst.occurrences(from: instant("2026-10-24T22:00:00Z"), to: instant("2026-10-25T23:00:00Z"))
    try checks.check("repeated 2:30 happens once, the first time", autumn.count == 1 && autumn[0].start == instant("2026-10-25T00:30:00Z"))
    try dst.add(RoutineDraft(title: "tarde", recurrence: .daily, startMinutes: 23 * 60 + 30, durationMinutes: 60, firstDay: "2026-11-09"))
    let crossing = dst.occurrences(from: instant("2026-11-09T23:00:00Z"), to: instant("2026-11-10T23:00:00Z")).filter { $0.title == "tarde" }
    try checks.check("a routine crossing midnight shows in the next day's range too", crossing.map(\.day) == ["2026-11-09", "2026-11-10"])
    let york = RoutineStore(directory: directory, calendar: calendar("America/New_York")); try york.load()
    try checks.check("day keys follow the store's time zone", RoutineDays.key(instant("2026-11-09T03:00:00Z"), calendar("America/New_York")) == "2026-11-08"
        && york.occurrences(from: instant("2026-11-09T05:00:00Z"), to: instant("2026-11-10T05:00:00Z")).first { $0.title == "gimnasio" }?.start == instant("2026-11-09T13:00:00Z"))

    // Bounded work: a long streak over a year of checks.
    let long = RoutineStore(directory: directory.appendingPathComponent("long"), calendar: madrid)
    let routine = try long.add(RoutineDraft(title: "año", recurrence: .daily, startMinutes: 600, durationMinutes: 10, firstDay: "2025-11-09")).routine
    var checkedDays = Set<String>(); var day = RoutineDays.date("2025-11-09", madrid)!
    while day <= RoutineDays.date("2026-11-08", madrid)! { checkedDays.insert(RoutineDays.key(day, madrid)); day = madrid.date(byAdding: .day, value: 1, to: day)! }
    var stored = long.routines; stored[0].doneDays = checkedDays
    struct File: Encodable { var version = 1; var routines: [Routine] }
    try JSONEncoder().encode(File(routines: stored)).write(to: long.fileURL); try long.load()
    let started = Date(); let year = long.streak(id: routine.id, today: instant("2026-11-08T12:00:00Z"))
    try checks.check("a year-long streak is counted under 50 ms", year == 365 && Date().timeIntervalSince(started) < 0.05)
}
