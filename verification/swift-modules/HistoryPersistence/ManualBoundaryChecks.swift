import Foundation
@testable import Sessions
import Infrastructure

func manualBoundaryChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory:directory), clock = Clock()
    let sessions = try makeSessions(storage:document.sessions(),clock:clock), history = try makeSessionHistory(reading:sessions)
    for (name,a,b,effective) in [("zero",clock.now-60000,clock.now-60000,1.0),
        ("future",clock.now,clock.now+60000,60000), ("long",clock.now-86400001,clock.now,60000),
        ("no-effective",clock.now-60000,clock.now,0), ("too-effective",clock.now-60000,clock.now,60001)] {
        do {
            _ = try history.register(ManualWork(id:name,start:SessionTime.stamp(a),end:SessionTime.stamp(b),kind:"deep",objective:"Boundary",elapsedMs:effective))
            throw NSError(domain:"invalid manual accepted",code:1)
        } catch ManualWorkFailure.invalid {}
    }
    try expect(try sessions.records().count == 1 && document.historyJournal().pendingHistoryMutations().isEmpty, "invalid intervals/effective time create no partial records or intents")
    let day = Calendar.current.startOfDay(for:Date(timeIntervalSince1970:clock.now/1000))
    let start = day.addingTimeInterval(-1800), end = day.addingTimeInterval(1800)
    _ = try history.register(ManualWork(id:"midnight",start:SessionTime.stamp(start.timeIntervalSince1970*1000),end:SessionTime.stamp(end.timeIntervalSince1970*1000),kind:"shallow",objective:"Across midnight",elapsedMs:900000))
    let record = sessions.records().first { $0.id == "midnight" }!
    try expect(record.elapsedMs == 900000 && record.segments?[0].elapsedMs == 900000 && record.targetMs == 3600000, "local midnight keeps confirmed interval and explicit effective time")
}
