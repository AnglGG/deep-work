import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import TasksDomain

/// Every earlier shape of the files in Ángel's data folder opens in the composed app, keeps its records and keeps the keys
/// this version no longer reads. Add the previous shape here whenever a format changes.
@MainActor func oldDataChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock()
    func stamp(_ minutesAgo: Double) -> String { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: clock.now / 1000 - minutesAgo * 60)) }
    // The first web version: a rating and interruptions, no segments, no kind.
    let first: [String: Any] = ["id": "s1", "objective": "Tesis", "elapsedMs": 1_500_000, "endedAt": stamp(5000), "quality": 4, "interruptions": 2]
    // Segments and Google metadata, with fields only that version knew.
    let segments: [String: Any] = ["id": "s2", "objective": "Danza", "kind": "shallow", "mode": "stopwatch", "phase": "finished", "targetMs": 0,
        "elapsedMs": 600_000, "startedAt": stamp(3000), "endedAt": stamp(2990), "result": "Nota", "calendarEvent": ["id": "g1"],
        "calendarTarget": "work", "oldField": ["keep": true],
        "segments": [["start": stamp(3000), "end": stamp(2990), "elapsedMs": 600_000, "calendarEvent": ["id": "g1"], "oldSegment": 7]]]
    // Work entered by hand and a timer that ran past its target.
    let manual: [String: Any] = ["id": "s3", "objective": "A mano", "kind": "deep", "mode": "timer", "phase": "finished", "targetMs": 1_200_000,
        "elapsedMs": 1_200_000, "startedAt": stamp(2000), "endedAt": stamp(1980), "deepWorkRegistrationSource": "manual", "audioPaused": true]
    let overtime: [String: Any] = ["id": "s4", "objective": "De más", "kind": "deep", "mode": "stopwatch", "phase": "finished", "targetMs": 0,
        "overtimeFromMs": 600_000, "elapsedMs": 900_000, "startedAt": stamp(1000), "endedAt": stamp(985)]
    let active: [String: Any] = ["id": "s5", "objective": "Abierta", "kind": "deep", "mode": "timer", "phase": "paused", "targetMs": 1_500_000,
        "elapsedMs": 300_000, "startedAt": stamp(60), "since": NSNull(), "audioPaused": false,
        "segments": [["start": stamp(60), "end": stamp(55), "elapsedMs": 300_000]]]
    // Settings of what the app no longer has: sound, YouTube, the daily goal, usage.
    let settings: [String: Any] = ["minutes": 45, "kind": "deep", "mode": "timer", "appearance": "dark", "sound": "youtube", "volume": 20,
        "youtubeLibrary": [["id": "list:a", "url": "https://youtube.com/playlist?list=a"]], "dailyGoalMin": 240, "objectivePeriod": "week",
        "calendarEnabled": true, "calendarID": "work", "calendarPlans": ["work|p": ["outcome": "complete"]]]
    let ages: [(String, [String: Any])] = [
        ("primera versión", ["version": 1, "settings": ["minutes": 25], "sessions": [first], "active": NSNull()]),
        ("tramos y Google", ["version": 1, "settings": settings, "sessions": [segments, first], "active": NSNull(), "calendarDeletions": []]),
        ("actual", ["version": 1, "settings": settings, "sessions": [overtime, manual, segments, first], "active": active, "calendarDeletions": [], "unknownRoot": 42])]
    for (name, state) in ages {
        let directory = root.appendingPathComponent(name), organizer = directory.appendingPathComponent("Organizer")
        try FileManager.default.createDirectory(at: organizer, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("state.json")
        try JSONSerialization.data(withJSONObject: state).write(to: file)
        // The organizer's folder as older versions left it: retired keys, routines nobody reads, a task without the newer fields.
        let routines = Data(#"{"routines":[{"id":"r","title":"Leer"}]}"#.utf8), routinesFile = organizer.appendingPathComponent("routines.json")
        try routines.write(to: routinesFile)
        try Data(#"{"sessionTasks":{"s2":"t1"},"usageStrip":true,"dayReview":{"day":"2026-11-15"},"blockTasks":{"b1":[{"taskID":"t1","minutes":30}]}}"#.utf8)
            .write(to: organizer.appendingPathComponent("organizer-state.json"))
        try Data(#"{"items":[{"id":"t1","origin":{"todoist":{}},"originID":"1","title":"Danza","project":"","priority":4,"labels":[],"completed":false,"version":"v","postponedCount":0,"url":""}],"cursors":{"todoist":"c"},"units":[],"ownVersions":{}}"#.utf8)
            .write(to: organizer.appendingPathComponent("tasks.json"))

        let runtime = try NativeRuntime(directory: directory, clock: clock, service: CalendarServiceFake())
        let app = try composedApp(directory, runtime, clock)
        try app.start()
        try check("\(name): the app opens and reads its own files", spin { app.organizer.stateLoaded && app.organizer.tasks.refreshedAt != nil })
        let stored = state["sessions"] as! [[String: Any]], records = runtime.sessions.records()
        try check("\(name): every session is there with its time", records.map(\.id) == stored.map { $0["id"] as! String }
            && records.map(\.elapsedMs) == stored.map { ($0["elapsedMs"] as! NSNumber).doubleValue })
        try check("\(name): the open session stays open", runtime.sessions.snapshot().active?.id == (state["active"] as? [String: Any])?["id"] as? String)
        try check("\(name): tasks, links and an unread file are kept", app.organizer.tasks.item(id: "t1")?.title == "Danza" && app.organizer.tasks.loadError == nil
            && app.organizer.state.pauseNames.isEmpty && app.organizer.state.sessionTasks == ["s2": "t1"] && (try? Data(contentsOf: routinesFile)) == routines)
        // A change rewrites the file: nothing this version ignores may go with it.
        if runtime.sessions.snapshot().active == nil { try runtime.sessions.configure(SessionConfiguration(minutes: 50)) } else { try runtime.sessions.addTime(minutes: 15) }
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let kept = written["settings"] as! [String: Any], before = state["settings"] as! [String: Any]
        try check("\(name): retired settings survive a write", before.allSatisfy { key, value in
            key == "minutes" || (kept[key] as? NSObject) == (value as? NSObject) })
        let rows = written["sessions"] as! [[String: Any]]
        // `calendar…` is Google's answer: the first sync completes it, so only the session's own fields must stay as they were.
        func keeps(_ old: [String: Any], _ new: [String: Any]) -> Bool {
            old.allSatisfy { key, value in key.hasPrefix("calendar") || key == "segments" || (new[key] as? NSObject) == (value as? NSObject) }
                && zip(old["segments"] as? [[String: Any]] ?? [], new["segments"] as? [[String: Any]] ?? []).allSatisfy(keeps)
        }
        try check("\(name): every field of every session survives a write", rows.count == stored.count && zip(stored, rows).allSatisfy(keeps)
            && (state["unknownRoot"] as? Int) == (written["unknownRoot"] as? Int))
        app.shell.stop(); app.organizer.stop()
        let again = try NativeRuntime(directory: directory, clock: clock, service: CalendarServiceFake())
        try check("\(name): it reopens the same", again.sessions.records().map(\.elapsedMs) == records.map(\.elapsedMs) && again.sessions.records().map(\.id) == records.map(\.id))
    }
}
