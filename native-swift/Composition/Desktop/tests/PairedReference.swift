import AppKit
import NativeApp
import Sessions
import AppShell
import DesktopComposition
import CalendarDomain
import SoundDomain
@testable import SessionUI
@testable import CalendarUI

@MainActor func pairedReference(_ app: DesktopApplication, _ runtime: NativeRuntime, _ service: CalendarServiceFake,
    _ engine: Engine, _ clock: Clock, _ root: URL, _ name: String, _ check: (String, Bool) throws -> Void) throws {
    clock.now += 9000; app.session.pulse(); app.shell.refresh()
    let first = CalendarEvent(eventID: "paired", calendarID: "work", title: "Preparar la presentación del proyecto con un título muy largo que debe caber",
        start: CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 - 900)),
        end: CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 + 5400)))
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: clock.now/1000))
    // Typed step by step: the Swift 6.4 type checker gives up on the one-expression form.
    let mornings: [CalendarEvent] = [9, 11].map { (hour: Int) -> CalendarEvent in
        let start: Date = day.addingTimeInterval(TimeInterval(hour * 3600))
        let title: String = hour == 9 ? "Diseñar la entrega" : "Revisión del proyecto"
        return CalendarEvent(eventID: "morning-\(hour)", calendarID: "work", title: title,
            start: CalendarDates.text(start), end: CalendarDates.text(start.addingTimeInterval(2700)))
    }
    service.events = [first] + mornings
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    service.onChange(.storeChanged)
    let records = try JSONSerialization.jsonObject(with: JSONEncoder().encode(runtime.sessions.records()))
    var events = try JSONSerialization.jsonObject(with: JSONEncoder().encode(service.events)) as! [[String: Any]]
    for index in events.indices { events[index]["ownedWithoutGuests"] = service.events[index].ownedWithoutGuests }
    let settings: [String: Any] = ["minutes": 37, "kind": "shallow", "sound": "silent", "calendarEnabled": true,
        "calendarID": "work", "calendarVisibleIDs": ["work"], "youtubeLibrary": [], "youtubeURL": "", "volume": 20]
    let state: [String: Any] = ["version": 1, "settings": settings, "sessions": records, "calendarDeletions": []]
    let legacy = LegacyParityHost(size: app.shell.view.bounds.size, dark: name.hasPrefix("dark"),
        seed: try legacySeed(state, events: events, now: clock.now))
    _ = try legacy.run("for(let i=0;i<200&&!window.deepWork;i++)await new Promise(r=>setTimeout(r,10));if(!window.deepWork)throw Error('modules missing');await deepWork.configureCalendar();await new Promise(r=>setTimeout(r,100));return true;")
    app.session.refresh(); app.shell.view.layoutSubtreeIfNeeded()
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-prepared.png"))
    try legacy.capture(root.appendingPathComponent(name + "-legacy-prepared.png"))
    let metrics = try legacy.run("return Object.fromEntries(['session-view','session-form','objective','session-mode','upcoming','dial','start','agenda','sound-toggle','today-text'].map(id=>{let r=document.getElementById(id).getBoundingClientRect();return [id,{x:r.x,y:r.y,width:r.width,height:r.height}]}));")
    try JSONSerialization.data(withJSONObject: metrics, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-legacy-geometry.json"))
    _ = try legacy.run("document.getElementById('calendar-tab').click();await new Promise(r=>setTimeout(r,100));return true;")
    app.shell.navigate(.calendar)
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-calendar.png"))
    try legacy.capture(root.appendingPathComponent(name + "-legacy-calendar.png"))
    let legacyCalendar = try legacy.run("return {offset:document.getElementById('schedule-scroll').scrollTop,height:document.getElementById('schedule-scroll').clientHeight,documentHeight:document.getElementById('schedule-scroll').scrollHeight,events:window.parityEvents};") as! [String: Any]
    var comparison = legacyCalendar
    comparison["nativeOffset"] = app.calendar.scroll.contentView.bounds.minY
    comparison["nativeHeight"] = app.calendar.scroll.contentSize.height
    comparison["nativeDocumentHeight"] = app.calendar.timeline.frame.height
    try JSONSerialization.data(withJSONObject: comparison, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-paired-calendar-data.json"))
    try check(name + " Calendar identical event permissions", (legacyCalendar["events"] as? [[String: Any]])?.compactMap { $0["ownedWithoutGuests"] as? Bool } == service.events.map(\.ownedWithoutGuests))
    let hour = Double(Calendar.current.component(.hour, from: Date(timeIntervalSince1970:clock.now/1000)))
    let expectedOffset = min(max(0,(hour-1)*64), max(0,app.calendar.timeline.frame.height-app.calendar.scroll.contentSize.height))
    try check(name + " Calendar viewport gains height while retaining the same date", app.calendar.scroll.contentSize.height > (legacyCalendar["height"] as! Double) && abs(app.calendar.scroll.contentView.bounds.minY-expectedOffset) < 1)
    app.calendar.scroll.contentView.scroll(to: NSPoint(x: 0, y: 512))
    _ = try legacy.run("document.getElementById('schedule-scroll').scrollTop=512;return true;")
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-calendar-morning.png"))
    try legacy.capture(root.appendingPathComponent(name + "-legacy-calendar-morning.png"))
    app.shell.navigate(.session)
    try check(name + " paired legacy stays hidden and inactive", !legacy.window.isVisible && !NSApp.isActive)
    try pairedSoundHistory(app, runtime, engine, legacy, clock, root, name, check)
    legacy.web.stopLoading()
}
