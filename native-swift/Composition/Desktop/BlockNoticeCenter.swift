import AppKit
import UserNotifications

/// The system's notification centre, silent and at its normal level, so the concentration modes decide. Made only by `DesktopProduction`: a process without a bundle
/// cannot have one.
@MainActor final class BlockNoticeCenter: NSObject, NoticeBoard, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var allowed = false, asked = false, tokens: [(NotificationCenter, NSObjectProtocol)] = []
    weak var notices: OrganizerNotices?

    func begin(_ notices: OrganizerNotices) {
        self.notices = notices; center.delegate = self
        let start = UNNotificationAction(identifier: "empezar", title: "Empezar"), later = UNNotificationAction(identifier: "luego", title: "En 15 min"), join = UNNotificationAction(identifier: "unirse", title: "Unirse")
        center.setNotificationCategories([UNNotificationCategory(identifier: "bloque", actions: [start, later], intentIdentifiers: [], options: .customDismissAction),
            UNNotificationCategory(identifier: "bloque-justo", actions: [start], intentIdentifiers: [], options: .customDismissAction), UNNotificationCategory(identifier: "reunion", actions: [join], intentIdentifiers: [], options: .customDismissAction)])
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor () -> Void) {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(body) }))
        }
        let work = NSWorkspace.shared.notificationCenter
        on(work, NSWorkspace.willSleepNotification) { [weak notices] in notices?.leave() }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { on(work, name) { [weak notices] in notices?.leave() } }
        on(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")) { [weak notices] in notices?.leave() }
        // A timer does not count the time asleep.
        on(work, NSWorkspace.didWakeNotification) { [weak self] in self?.read() }
        on(.default, NSApplication.didBecomeActiveNotification) { [weak self] in self?.read() }
        read()
    }
    /// Whether they are allowed can change in the system's settings.
    private func read() {
        Task {
            let settings = await center.notificationSettings()
            allowed = Self.visible(settings.authorizationStatus, settings.alertSetting, settings.alertStyle); asked = settings.authorizationStatus != .notDetermined
            notices?.refresh()
        }
    }
    func ask() {
        guard !asked else { return }
        asked = true
        Task { _ = try? await center.requestAuthorization(options: [.alert]); read() }
    }
    var idle: TimeInterval? {
        guard allowed, CGDisplayIsAsleep(CGMainDisplayID()) == 0, let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session["CGSSessionScreenIsLocked"] as? Bool != true, session[kCGSessionOnConsoleKey as String] as? Bool != false else { return nil }
        // The table of the hardware: what a program posts goes to the one of the session.
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }
    func show(_ notice: HourNotice, done: @escaping @MainActor (Bool) -> Void) {
        let content = UNMutableNotificationContent()
        content.title = notice.title; content.body = notice.body; content.interruptionLevel = .active
        content.categoryIdentifier = notice.join ? "reunion" : notice.later ? "bloque" : "bloque-justo"
        content.userInfo = ["evento": notice.event, "hora": notice.start.timeIntervalSince1970]
        Task {
            allowed = await Self.give({ let now = await center.notificationSettings(); return Self.visible(now.authorizationStatus, now.alertSetting, now.alertStyle) }) {
                try await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
            }
            done(allowed)
        }
    }
    static func visible(_ status: UNAuthorizationStatus, _ alerts: UNNotificationSetting, _ style: UNAlertStyle) -> Bool { status == .authorized && alerts == .enabled && style != .none }
    /// Whether he sees it. Asked just before: he can turn them off, or leave them without a banner, at any time and from another app.
    static func give(_ visible: () async -> Bool, _ add: () async throws -> Void) async -> Bool {
        guard await visible() else { return false }
        do { try await add(); return true } catch { return false }
    }
    func keep(_ ids: Set<String>) {
        Task { center.removeDeliveredNotifications(withIdentifiers: await center.deliveredNotifications().map(\.request.identifier).filter { !ids.contains($0) }) }
    }
    func clear() { center.removeAllDeliveredNotifications() }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo, action = response.actionIdentifier
        guard let event = info["evento"] as? String, let hour = info["hora"] as? TimeInterval else { return }
        answer(action == UNNotificationDismissActionIdentifier ? .close : OrganizerNotices.Answer(rawValue: action) ?? .open, event, Date(timeIntervalSince1970: hour))
    }
    private func answer(_ answer: OrganizerNotices.Answer, _ event: String, _ start: Date) { notices?.answer(answer, event, start) }
}
