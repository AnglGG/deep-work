import AppKit
@testable import DesktopComposition
@testable import PlannerUI

/// Left open overnight, the planner showing today moves on to the new day at midnight; one moved to another week stays.
@MainActor func organizerMidnightChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, calendar = Calendar.current
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: fixture.today)!
    organizer.render()
    fixture.clock.now = tomorrow.addingTimeInterval(60).timeIntervalSince1970 * 1000
    organizer.render()
    try check("After midnight the planner showing today shows the new day", calendar.isDate(organizer.anchor, inSameDayAs: tomorrow)
        && calendar.isDate(organizer.screen.planner.grid.state.anchor, inSameDayAs: tomorrow))
    let elsewhere = calendar.date(byAdding: .day, value: 14, to: tomorrow)!
    organizer.anchor = elsewhere; organizer.render()
    fixture.clock.now = calendar.date(byAdding: .day, value: 1, to: tomorrow)!.addingTimeInterval(60).timeIntervalSince1970 * 1000
    organizer.render()
    try check("A planner moved to another day stays there after midnight", calendar.isDate(organizer.anchor, inSameDayAs: elsewhere))
    // The day before today, in the day view: its range ends at today's midnight, which is not inside it.
    let today = calendar.startOfDay(for: Date(timeIntervalSince1970: fixture.clock.now / 1000))
    let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
    organizer.mode = .day; organizer.anchor = yesterday; organizer.render()
    fixture.clock.now = calendar.date(byAdding: .day, value: 1, to: today)!.addingTimeInterval(60).timeIntervalSince1970 * 1000
    organizer.render()
    try check("The day view of yesterday stays there after midnight", calendar.isDate(organizer.anchor, inSameDayAs: yesterday))
}
