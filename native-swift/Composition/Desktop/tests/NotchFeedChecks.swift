import AppKit
import TasksDomain
import TasksUI
import AppShell
@testable import DesktopComposition

/// The notch's tabs fed by composition: the now-playing stream and today's tasks. Pure, no app.
func notchFeedChecks(_ check: (String, Bool) throws -> Void) throws {
    var stream = NowPlayingStream()
    let cover = NSImage(size: NSSize(width: 40, height: 20), flipped: false) { rect in NSColor.systemPink.setFill(); rect.fill(); return true }
    let png = NSBitmapImageRep(data: cover.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    func line(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }
    let full = stream.apply(line(["type": "data", "diff": false, "payload": ["title": "Lofi", "artist": "Chillhop", "playing": true,
        "duration": 200.0, "elapsedTime": 20.0, "timestamp": "2026-11-16T10:00:00Z", "bundleIdentifier": "com.spotify.client",
        "artworkData": png.base64EncodedString()]]))
    let first = stream.nowPlaying(app: "Spotify", artwork: nil, tint: nil)
    try check("Now playing: a full payload gives title, artist, state, duration and the artwork once",
              full?.artworkChanged == true && full?.artwork == png && first?.title == "Lofi" && first?.artist == "Chillhop"
              && first?.playing == true && first?.duration == 200 && stream.bundleID == "com.spotify.client"
              && first?.elapsed(at: ISO8601DateFormatter().date(from: "2026-11-16T10:00:30Z")!) == 50)
    let pause = stream.apply(line(["type": "data", "diff": true, "payload": ["playing": false, "elapsedTime": 30.0]]))
    try check("Now playing: a diff merges without decoding the artwork again",
              pause?.artworkChanged == false && stream.nowPlaying(app: "", artwork: nil, tint: nil)?.playing == false
              && stream.nowPlaying(app: "", artwork: nil, tint: nil)?.title == "Lofi")
    _ = stream.apply(line(["type": "data", "diff": true, "payload": ["artist": NSNull()]]))
    try check("Now playing: null in a diff removes the key", stream.nowPlaying(app: "", artwork: nil, tint: nil)?.artist == "")
    let cleared = stream.apply(line(["type": "data", "diff": false, "payload": [String: Any]()]))
    try check("Now playing: an empty full payload means nothing plays and drops the artwork",
              cleared?.artworkChanged == true && cleared?.artwork == nil && stream.nowPlaying(app: "", artwork: nil, tint: nil) == nil)
    try check("Now playing: other lines are ignored", stream.apply(Data("{\"type\":\"error\"}".utf8)) == nil && stream.apply(Data("x".utf8)) == nil)
    let thumb = NowPlayingAdapter.thumbnail(png)
    var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
    thumb?.tint?.usingColorSpace(.sRGB)?.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
    try check("Now playing: artwork scales to a 216 px square with its average color as tint",
              thumb?.image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width == 216 && saturation > 0.3 && brightness >= 0.35)

    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let now = ISO8601DateFormatter().date(from: "2026-11-16T10:00:00Z")!
    let items = [
        TaskItem(id: "late", origin: .todoist, originID: "1", title: "Atrasada", project: "Budgy", due: TaskDue(date: "2026-11-14"), version: "v"),
        TaskItem(id: "timed", origin: .todoist, originID: "2", title: "Con hora", due: TaskDue(date: "2026-11-16", time: "09:00"), estimateMinutes: 45, version: "v"),
        TaskItem(id: "open", origin: .todoist, originID: "3", title: "Sin hora", project: "Deep Work", due: TaskDue(date: "2026-11-16"), version: "v"),
        TaskItem(id: "done", origin: .todoist, originID: "4", title: "Hecha", due: TaskDue(date: "2026-11-16"), completed: true, version: "v"),
        TaskItem(id: "child", origin: .todoist, originID: "5", title: "Subtarea", due: TaskDue(date: "2026-11-16"), parentID: "open", version: "v"),
        TaskItem(id: "later", origin: .todoist, originID: "6", title: "Mañana", due: TaskDue(date: "2026-11-17"), version: "v")]
    let listed = OrganizerNotch.tasks(items, now: now, calendar: calendar, project: { $0.project.isEmpty ? nil : $0.project })
    try check("Notch tasks: overdue and today's open first (by time), then done; subtasks and other days out",
              listed.tasks.map(\.id) == ["late", "timed", "open", "done"] && listed.done == 1 && listed.total == 4 && listed.more == 0)
    try check("Notch tasks: detail says project, origin, estimate and «atrasada»; a project gets a stable tint",
              listed.tasks[0].detail.hasPrefix("Budgy · ") && listed.tasks[0].detail.hasSuffix("atrasada") && listed.tasks[1].detail.hasSuffix("45 min")
              && listed.tasks[0].tint != nil && listed.tasks[1].tint == nil && OrganizerNotch.tint("Budgy") == OrganizerNotch.tint("Budgy"))
    let extra = (0..<14).map { TaskItem(id: "p\($0)", origin: .todoist, originID: "p\($0)", title: "Objetivo", priority: 1, version: "v") }
    let agenda = TaskColumnContext(today: TaskToday(order: extra.map(\.id), estimates: ["p0": 20]))
    let capped = OrganizerNotch.tasks(items + extra, now: now, calendar: calendar, active: "p13", context: agenda, project: { _ in nil })
    try check("P1s without dates lead Hoy, Ritmo counts all loaded tasks and the active one fits",
        capped.tasks.first?.detail.hasSuffix("20 min") == true && capped.tasks[11].id == "p13" && capped.total == 18 && capped.more == 5)
    let undated = OrganizerNotch.tasks(items + extra, now: now, calendar: calendar, active: "p1",
        context: TaskColumnContext(activeID: "p1"), project: { _ in nil })
    try check("An active undated task appears once outside the day list", undated.tasks.map(\.id) == ["p1", "late", "timed", "open", "done"])
    let few = OrganizerNotch.tasks(items, now: now, calendar: calendar, limit: 1, project: { _ in nil })
    try check("Notch tasks: beyond the limit, the rest is counted as «más»", few.tasks.map(\.id) == ["late", "done"] && few.more == 2)
    let kept = OrganizerNotch.tasks(items, now: now, calendar: calendar, limit: 1, active: "open", project: { _ in nil })
    try check("Notch tasks: the task being worked on keeps a place past the limit", kept.tasks.map(\.id) == ["open", "done"] && kept.more == 2)
    let runningBlock = OrganizerNotch.tasks(items, now: now, calendar: calendar, active: "later", blockTaskIDs: ["open", "later"], project: { $0.project.isEmpty ? nil : $0.project })
    try check("Notch tasks: a running block pins its open tasks (even from another day) at the top, active first",
        runningBlock.tasks.prefix(2).map(\.id) == ["later", "open"]
            && runningBlock.tasks[0].detail.contains("en este bloque") && runningBlock.tasks[1].detail.contains("en este bloque")
            && runningBlock.tasks.filter { $0.id == "open" }.count == 1)
}
