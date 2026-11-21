import AppKit
@testable import DesktopComposition
import ActivityDomain
@testable import AppShell

/// Distraction during a deep session (docs and RESULTS «screen-time-distractions»): the notch alert once 90 s of
/// distraction are worked, «Permitir aquí», the re-arm after an answer, the summary at the end and no watch in a
/// shallow session. The clock is the fixture's; usage comes from fakes.
@MainActor func organizerDistractionChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("distraction"), usage: [])
    try check("Distraction fixture starts", try fixture.start())
    let organizer = fixture.organizer, shell = fixture.app.shell!, watch = organizer.distractionWatch
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    func at(_ minute: Int, _ second: Int = 0) -> Date { fixture.at(10, 0).addingTimeInterval(TimeInterval(minute * 60 + second)) }
    func phone(_ id: String, _ from: Date, _ to: Date) -> UsageInterval { UsageInterval(device: .iphone, bundleID: id, appName: nil, start: from, end: to) }
    let fake = UsageFake()
    var evaluations = 0
    var phoneUse: [UsageInterval] { get { fake.locked { $0.phoneUse } } set { fake.locked { $0.phoneUse = newValue } } }
    var macReads: Int { fake.locked { $0.macReads } }
    var phoneReads: Int { fake.locked { $0.phoneReads } }
    organizer.services.macUsage = { _, _ in fake.locked { $0.macReads += 1 }; return [] }
    organizer.services.iPhoneUsage = { _ in .success(fake.locked { $0.phoneReads += 1; return $0.phoneUse }) }
    watch.evaluated = { evaluations += 1 }
    func evaluate(_ date: Date) -> Bool {
        let before = evaluations
        setClock(date); organizer.watchDistractions()
        return spin { evaluations > before }
    }

    // «Lo hecho» of a deep block: the apps of its time, the distraction named, and «Permitir aquí» from the card.
    setClock(fixture.at(8))
    organizer.screen.planner.onCreateBlock(fixture.at(8), fixture.at(9), "Escribir informe", false)
    let block = fixture.service.events.first { $0.title == "Escribir informe" }!
    phoneUse = [phone("com.zhiliaoapp.musically", fixture.at(8).addingTimeInterval(600), fixture.at(8).addingTimeInterval(1200)),
                phone("net.whatsapp.WhatsApp", fixture.at(8).addingTimeInterval(1800), fixture.at(8).addingTimeInterval(2100))]
    setClock(fixture.at(9, 30))
    var read = false
    Task { await organizer.readUsage(); read = true }
    try check("Usage of the block is read", spin { read })
    organizer.render()
    let card = organizer.blockDetail(block.eventID)
    try check("The block card says «15 de 60 min en TikTok/WhatsApp» and lists the apps, the longest first", card?.doneSummary == "15 de 60 min en TikTok/WhatsApp"
        && card?.done.map(\.name) == ["TikTok", "WhatsApp"] && card?.done.first?.distraction == true && card?.done.first?.iPhone == true)
    try check("The card lists each focus use with its app, device and hours", card?.focusUses.map(\.name) == ["TikTok", "WhatsApp"]
        && card?.focusUses.allSatisfy(\.iPhone) == true && card?.focusUses.first?.seconds == 600)
    try check("The calendar item paints both distraction spans", organizer.screen.planner.state.items.first { $0.id == block.eventID }?.distraction.count == 2)
    organizer.screen.planner.onAllowApp(block.eventID, "TikTok")
    let allowed = organizer.blockDetail(block.eventID)
    try check("«Permitir aquí» on the card allows TikTok in that block only", allowed?.doneSummary == "5 de 60 min en WhatsApp" && allowed?.done.first?.distraction == false
        && organizer.state.distractionAllowed[block.eventID] == ["com.ss.iphone.ugc.Ame", "com.zhiliaoapp.musically"])

    // Ajustes › Distracciones.
    let settings = organizer.settingsView()
    try check("Ajustes shows the standard list", settings.distractions.stringValue == DistractionList.standard.text)
    settings.distractions.stringValue = "TikTok, Candy Crush"; settings.distractionsSave.performClick(nil)
    try check("Ajustes refuses an unknown name and keeps the list", settings.status.stringValue.contains("Candy Crush") && organizer.state.distractions == nil)
    settings.distractions.stringValue = "TikTok, Instagram, com.ejemplo.Juego"; settings.distractionsSave.performClick(nil)
    try check("Ajustes saves the edited list in the organizer state", organizer.state.distractions?.apps.map(\.name) == ["TikTok", "Instagram", "Juego"]
        && settings.status.stringValue == "Distracciones: TikTok, Instagram, com.ejemplo.Juego.")
    settings.distractions.stringValue = DistractionList.standard.text; settings.distractionsSave.performClick(nil)
    try check("Back to the standard list it is kept as standard", organizer.state.distractions == nil)

    // The Day view's activity strip: everything is work except the distraction list.
    let modeBefore = organizer.mode, anchorBefore = organizer.anchor
    organizer.mode = .day; organizer.anchor = fixture.at(8); organizer.render()
    func apps() -> [String] { organizer.screen.planner.state.activity.flatMap { $0.apps.map { "\($0.name)|\($0.distraction)|\($0.iPhone)" } } }
    let strip = apps()
    try check("The Day view shows stretches of use with their apps: TikTok and WhatsApp as distraction on the iPhone (\(strip))",
        strip == ["TikTok|true|true", "WhatsApp|true|true"])
    settings.distractions.stringValue = "TikTok"; settings.distractionsSave.performClick(nil)
    try check("Anything out of the distraction list is work", apps() == ["TikTok|true|true", "WhatsApp|false|true"])
    settings.distractions.stringValue = DistractionList.standard.text; settings.distractionsSave.performClick(nil)
    organizer.mode = .threeDays; organizer.render()
    try check("Three days carry the activity too (the planner draws it where columns have room)",
        apps() == ["TikTok|true|true", "WhatsApp|true|true"])
    // A stretch past midnight is split at the day boundary: each day counts only its own minutes.
    let night = OrganizerReading(usage: [UsageInterval(device: .mac, bundleID: "com.t3tools.t3code", appName: "T3 Code",
        start: fixture.at(23, 40), end: fixture.at(23, 40).addingTimeInterval(2400))])
    let split = OrganizerPlan.activity(night, range: DateInterval(start: fixture.at(0), end: fixture.at(0).addingTimeInterval(2 * 86400)), calendar: organizer.calendar)
    try check("A stretch across midnight shows 20 min in each day (\(split.map(\.minutes)))", split.map(\.minutes) == [20, 20] && split.map { $0.apps.first?.minutes } == [20, 20])
    // Two lanes from the original intervals: the Mac keeps the time the iPhone overlapped; the iPhone is drawn to scale.
    let both = OrganizerReading(usage: [
        UsageInterval(device: .mac, bundleID: "com.t3tools.t3code", appName: "T3 Code", start: fixture.at(10), end: fixture.at(11)),
        UsageInterval(device: .iphone, bundleID: "com.zhiliaoapp.musically", appName: "TikTok", start: fixture.at(10, 20), end: fixture.at(10, 30)),
        UsageInterval(device: .iphone, bundleID: "com.zhiliaoapp.musically", appName: "TikTok", start: fixture.at(10, 31), end: fixture.at(10, 33)),
        UsageInterval(device: .iphone, bundleID: "net.whatsapp.WhatsApp", appName: "WhatsApp", start: fixture.at(10, 50), end: fixture.at(10, 51))])
    let lanes = OrganizerPlan.activity(both, range: DateInterval(start: fixture.at(0), duration: 86400), calendar: organizer.calendar)
    let macLane = lanes.filter { !$0.iPhone }, phoneLane = lanes.filter(\.iPhone)
    try check("The Mac's lane keeps the hour the iPhone overlapped (\(macLane.map(\.minutes)))",
        macLane.map(\.minutes) == [60] && macLane.first?.apps.map(\.name) == ["T3 Code"])
    try check("The iPhone's lane joins a 1-minute pause, keeps a 1-minute glance and counts only used minutes (\(phoneLane.map(\.usedMinutes)))",
        phoneLane.map { [$0.start, $0.end] } == [[fixture.at(10, 20), fixture.at(10, 33)], [fixture.at(10, 50), fixture.at(10, 51)]]
        && phoneLane.map(\.usedMinutes) == [12, 1] && phoneLane.allSatisfy { $0.apps.allSatisfy(\.iPhone) })
    let glances = OrganizerPlan.activity(OrganizerReading(usage: [
        UsageInterval(device: .iphone, bundleID: "com.apple.mobilenotes", appName: "Notas", start: fixture.at(12), end: fixture.at(12).addingTimeInterval(35)),
        UsageInterval(device: .iphone, bundleID: "com.apple.mobilesafari", appName: "Safari", start: fixture.at(12).addingTimeInterval(35), end: fixture.at(12).addingTimeInterval(70))]),
        range: DateInterval(start: fixture.at(0), duration: 86400), calendar: organizer.calendar)
    try check("An iPhone stretch rounds its total once from the seconds: two 35 s uses read 1 min (\(glances.map(\.usedMinutes)))",
        glances.map(\.usedMinutes) == [1])
    organizer.mode = .week; organizer.render()
    try check("The week carries no activity strip", organizer.screen.planner.state.activity.isEmpty)
    organizer.mode = modeBefore; organizer.anchor = anchorBefore; organizer.render()
    phoneUse = []

    setClock(at(0))
    organizer.startSession(title: "Escribir capítulo", minutes: 60, kind: "deep", taskID: nil)
    let sessionID = fixture.runtime.sessions.snapshot().active?.id
    try check("A deep session is watched from its start, keyed by itself without a block", watch.watched?.deep == true
        && watch.watched?.sessionID == sessionID && watch.watched?.key == sessionID && watch.timer != nil)
    let readsBefore = (macReads, phoneReads)
    setClock(at(1)); organizer.watchDistractions()
    try check("Under 90 s worked nothing is read nor shown", macReads == readsBefore.0 && phoneReads == readsBefore.1 && shell.notchNotice == nil)

    phoneUse = [phone("com.burbn.instagram", at(0, 30), at(2, 30))]
    try check("90 s of Instagram on the iPhone are evaluated off the main thread", evaluate(at(3)) && macReads == readsBefore.0 + 1 && phoneReads == readsBefore.1 + 1)
    try check("The notch says «iPhone · Instagram · 2 min» over the running session, with «Permitir aquí»",
        shell.notchNotice?.text == "iPhone · Instagram · 2 min" && shell.notchNotice?.fold == "Permitir aquí"
        && shell.notchNotice?.overSession == true && watch.notice == shell.notchNotice?.text)
    shell.notchNotice?.onFold()
    try check("«Permitir aquí» allows Instagram for this session and saves it in the organizer state",
        shell.notchNotice == nil && organizer.state.distractionAllowed[sessionID ?? ""] == ["com.burbn.instagram"]
        && (try? JSONDecoder().decode(OrganizerState.self, from: Data(contentsOf: fixture.directory.appendingPathComponent("organizer-state.json"))))?
            .distractionAllowed[sessionID ?? ""] == ["com.burbn.instagram"])

    phoneUse.append(phone("com.burbn.instagram", at(3), at(6)))
    try check("An allowed app never alerts again in its session", evaluate(at(6, 30)) && shell.notchNotice == nil)
    phoneUse.append(phone("com.zhiliaoapp.musically", at(7), at(9)))
    try check("The iPhone is read at most once a minute", { let reads = phoneReads; _ = evaluate(at(7, 0)); return phoneReads == reads }())
    try check("Another app re-arms: «iPhone · TikTok · 2 min»", evaluate(at(9, 30)) && shell.notchNotice?.text == "iPhone · TikTok · 2 min")
    shell.notchNotice?.onOpen()
    try check("Answering the alert hides it without allowing the app", shell.notchNotice == nil && organizer.state.distractionAllowed[sessionID ?? ""] == ["com.burbn.instagram"])
    try check("After an answer only new distraction counts", evaluate(at(11)) && shell.notchNotice == nil)

    // A pause never counts: the alert threshold is over worked time only.
    setClock(at(11)); try fixture.runtime.commands.pause()
    phoneUse.append(phone("com.zhiliaoapp.musically", at(11), at(14)))
    setClock(at(14)); organizer.watchDistractions()
    try check("Paused, nothing is evaluated", shell.notchNotice == nil && watch.watched != nil)
    setClock(at(14)); try fixture.runtime.commands.resume()

    setClock(at(15)); try fixture.runtime.commands.finish()
    try check("Ending the session gives the summary of worked time in the notch, outside the session",
        spin { shell.notchNotice?.text == "2 de 12 min en TikTok" } && shell.notchNotice?.overSession == false
        && shell.notchNotice?.fold == "Vale" && watch.watched == nil)
    shell.notchNotice?.onFold()
    try check("«Vale» hides the summary", shell.notchNotice == nil && watch.notice == nil)

    // A shallow session (uploading a video to TikTok) is never watched.
    phoneUse = [phone("com.zhiliaoapp.musically", at(16), at(20))]
    setClock(at(16)); let reads = phoneReads
    organizer.startSession(title: "Subir vídeo", minutes: 30, kind: "shallow", taskID: nil)
    setClock(at(20)); organizer.watchDistractions()
    try check("A shallow session never alerts", watch.watched?.deep == false && shell.notchNotice == nil && phoneReads == reads)
    setClock(at(21)); try fixture.runtime.commands.finish()
    try check("…nor sums distraction at its end", shell.notchNotice == nil && watch.watched == nil && watch.timer == nil)
}

/// Usage the watch reads off the main thread; the checks change and count it on the main thread.
final class UsageFake: @unchecked Sendable {
    struct Values { var phoneUse: [UsageInterval] = [], macReads = 0, phoneReads = 0 }
    private let lock = NSLock()
    private var values = Values()
    func locked<T>(_ body: (inout Values) -> T) -> T { lock.lock(); defer { lock.unlock() }; return body(&values) }
}
