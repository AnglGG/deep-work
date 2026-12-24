import Foundation
import Observation
import os
import PhoneCore
import UserNotifications

/// What the screen says of the notices.
@MainActor final class NoticeState: Observable {
    static let shared = NoticeState()
    /// «¿Te aviso cuando sea la hora?», waiting to be shown.
    @Shown var wanted = false
    /// Allowed, and iOS refuses them once and again.
    @Shown var failing = false
}

/// Local notifications for birthdays, due dates and the hour of each block. Permission is asked the first time he puts something that needs it, never on opening the app.
@MainActor final class Notices: NSObject, UNUserNotificationCenterDelegate, NoticeCentre {
    static let shared = Notices()
    private let center = UNUserNotificationCenter.current()
    /// The app's: goes to the Mac and back, with the time iOS gives for it, and opens the day at a block, or its call.
    var sync: () -> Task<Void, Never> = { Task {} }
    var open: (BlockNotice, _ join: Bool) -> Void = { _, _ in }
    /// The app's: «Empezar» opens it, and there it says what it pushed, or that it has not begun.
    var say: (String) -> Void = { _ in }
    /// The app's: opens the list.
    var list: () -> Void = {}
    /// Whether he is looking.
    var active: () -> Bool = { false }
    private var last: Task<Void, Never>?, again: Task<Void, Never>?
    private lazy var desk = NoticeDesk(self, memory: NoticeMemory(Place.shared))
    /// How blocks and meetings speak; the rest, normal.
    private static let level = UNNotificationInterruptionLevel.active

    func begin() {
        center.delegate = self
        let yes = UNNotificationAction(identifier: "si", title: "Sí, apúntalo", options: [])
        let start = UNNotificationAction(identifier: "empezar", title: "Empezar", options: [.foreground]), later = UNNotificationAction(identifier: "luego", title: "En 15 min", options: [])
        let join = UNNotificationAction(identifier: "unirse", title: "Unirse", options: [.foreground])
        center.setNotificationCategories(Set(Self.due + [UNNotificationCategory(identifier: "regalo", actions: [yes], intentIdentifiers: []),
            UNNotificationCategory(identifier: "bloque", actions: [start, later], intentIdentifiers: []),
            UNNotificationCategory(identifier: "bloque-justo", actions: [start], intentIdentifiers: []),
            UNNotificationCategory(identifier: "reunion", actions: [join], intentIdentifiers: [])]))
    }
    /// He has just put or moved something that will have its notice. iOS lets nobody say why in its own question, so ours goes first, once.
    func needed() async {
        #if DEBUG || MEDIR
        if UserDefaults.standard.bool(forKey: "sinPermisos") { return }
        let again = UserDefaults.standard.bool(forKey: "preguntar")
        #else
        let again = false
        #endif
        guard await center.notificationSettings().authorizationStatus == .notDetermined || again, Place.shared?.bool(forKey: "preguntado") != true else { return await schedule() }
        NoticeState.shared.wanted = true
    }
    /// With «Ahora no», iOS is told without asking him anything (`.provisional`): only so does the app have its place in Ajustes › Notificaciones.
    func answer(_ yes: Bool) async {
        NoticeState.shared.wanted = false
        _ = try? await center.requestAuthorization(options: yes ? [.alert, .sound] : [.alert, .sound, .provisional])
        // Closed with the system's question on screen: nobody has answered.
        if await center.notificationSettings().authorizationStatus != .notDetermined { Place.shared?.set(true, forKey: "preguntado") }
        await schedule()
    }
    /// One after the other, each with the day the file has then: an older one never lands on a newer one.
    func schedule() async {
        let before = last, own = Task { await before?.value; await place() }
        last = own; await own.value
    }
    private func place() async {
        // After «Ahora no» it is `.provisional`, and nothing is scheduled (`testSayingNoGivesNothing`); once he turns something on in Ajustes, `.authorized`.
        if await center.notificationSettings().authorizationStatus == .authorized {
            await desk.place(Place.store, now: Place.now, Place.calendar, counts: active())
        } else { desk.off() }
        NoticeState.shared.failing = desk.refusals > 1
        guard desk.again, again == nil else { return }
        again = Task { try? await Task.sleep(for: .seconds(NoticeDesk.pause)); again = nil; if active() { await schedule() } }
    }

    // MARK: iOS's centre

    /// What it answered to the last one it refused, for `NoticeWindow`.
    private(set) static var refused: String?
    func waiting() async -> [NoticeRecord] { await center.pendingNotificationRequests().map(Self.record) }
    func given() async -> [NoticeRecord] { await center.deliveredNotifications().map { Self.record($0.request) } }
    func cancel(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }
    func withdraw(_ ids: [String]) { center.removeDeliveredNotifications(withIdentifiers: ids) }
    func correct(_ notice: PlannedNotice) async {
        let content = Self.content(notice); content.sound = nil; content.interruptionLevel = .passive
        try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
    }
    func lift(_ id: String) async {
        guard let given = await center.deliveredNotifications().first(where: { $0.request.identifier == id }), let content = given.request.content.mutableCopy() as? UNMutableNotificationContent else { return }
        content.sound = nil; content.interruptionLevel = .passive
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
    private static func content(_ notice: PlannedNotice) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notice.title; content.body = notice.body; content.sound = .default; content.categoryIdentifier = notice.buttons; content.threadIdentifier = notice.pile
        if !notice.things.isEmpty { content.userInfo = ["cosas": notice.things.map(\.id)] }
        if let thing = notice.alone, let data = try? JSONEncoder().encode(thing) { content.userInfo["cosa"] = data }
        if let offer = notice.offer, let data = try? JSONEncoder().encode(offer) { content.userInfo = ["tarea": data] }
        if let block = notice.block, let data = try? JSONEncoder().encode(block) { content.userInfo = ["bloque": data]; content.interruptionLevel = level }
        return content
    }
    func add(_ notice: PlannedNotice, now: Date) async throws {
        let content = Self.content(notice)
        // Whole seconds, and never before its hour: it would be asked for again.
        var when = Place.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Place.real(notice.at).timeIntervalSince1970.rounded(.up)))
        // A block is an instant; a birthday, the morning of wherever he is.
        if notice.block != nil { when.timeZone = TimeZone(identifier: Place.calendar.timeZone.identifier) }
        let left = notice.at.timeIntervalSince(now)
        // A date that goes by while it is being asked for would never come.
        let trigger: UNNotificationTrigger = left < 5 ? UNTimeIntervalNotificationTrigger(timeInterval: max(1, left), repeats: false) : UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        do { try await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger)); Self.refused = nil } catch { Self.refused = "\(notice.id): \(error)"; throw error }
    }
    private static func record(_ request: UNNotificationRequest) -> NoticeRecord {
        let content = request.content, block = block(content)
        return NoticeRecord(id: request.identifier, title: content.title, body: content.body, buttons: content.categoryIdentifier, block: block, things: content.userInfo["cosas"] as? [String] ?? [],
                            next: (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate().map { Place.now($0) }, old: block != nil && request.trigger != nil && (content.interruptionLevel != level || content.threadIdentifier.isEmpty))
    }
    private static func block(_ content: UNNotificationContent) -> BlockNotice? { (content.userInfo["bloque"] as? Data).flatMap { try? JSONDecoder().decode(BlockNotice.self, from: $0) } }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .list] }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request, action = response.actionIdentifier
        do {
            if let block = Self.block(request.content) { return try await answer(action, block) }
            guard action == "si", let task = (request.content.userInfo["tarea"] as? Data).flatMap({ try? JSONDecoder().decode(TaskEntry.self, from: $0) }) else { return try await settle(action, request.content) }
            try Place.store.update { a in if a.task(task.id) == nil { a.tasks.insert(task, at: 0) } }
            _ = sync(); Place.changed(); await schedule()
        } catch {
            // Not written, or not even read: the notice again, that pressed had gone, with its buttons. He would think it was done.
            let why = error as NSError; Logger(subsystem: "local.angel.deepwork", category: "avisos").error("«\(action, privacy: .public)» no se ha guardado: \(why.domain, privacy: .public) \(why.code)")
            if action == "empezar" { say("No se ha podido guardar") }
            guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return }
            if action == "si" { content.title = "No se ha podido apuntar"; content.body = (request.content.userInfo["tarea"] as? Data).flatMap { try? JSONDecoder().decode(TaskEntry.self, from: $0) }?.title ?? "" }
            else { content.body = "No se ha podido guardar. Prueba otra vez." }
            try? await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil))
        }
    }
    var reply: NoticeReply { NoticeReply(Place.store, now: { Place.now }, Place.calendar, sync: sync) }
    private func answer(_ action: String, _ block: BlockNotice) async throws {
        switch action {
        case "empezar": try await reply.start(block) { others in Place.changed(); show(block); if let others { say(others) }; await schedule() }
        case "luego": if let agenda = try await reply.later(block, saved: { Place.changed(); await schedule() }) { await full(block, agenda) }
        case "unirse": show(block, join: true)
        case UNNotificationDefaultActionIdentifier: show(block)
        default: break
        }
    }
    /// Where it is now, begun or moved since.
    private func show(_ block: BlockNotice, join: Bool = false) {
        var block = block; if let now = (try? Place.store.read())?.block(block.id) { block.start = now.start }
        open(block, join)
    }
    /// The day filled up since it was offered: it says so, and the block still waits.
    private func full(_ block: BlockNotice, _ agenda: Agenda) async {
        let content = UNMutableNotificationContent()
        content.title = agenda.block(block.id)?.title ?? ""; content.body = "No cabe en 15 min."; content.categoryIdentifier = "bloque-justo"; content.threadIdentifier = PlannedNotice.blocks; content.interruptionLevel = Self.level
        if let data = try? JSONEncoder().encode(block) { content.userInfo = ["bloque": data] }
        try? await center.add(UNNotificationRequest(identifier: block.key, content: content, trigger: nil))
    }
}
