import Foundation
import PhoneCore
import UserNotifications

/// Local notifications for birthdays and due dates. Permission is asked the first time something needs it.
@MainActor final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    private let center = UNUserNotificationCenter.current()

    func begin() {
        center.delegate = self
        let yes = UNNotificationAction(identifier: "si", title: "Sí, apúntalo", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "regalo", actions: [yes], intentIdentifiers: [])])
    }
    /// Something with a date was just written.
    func needed(_ agenda: Agenda) async {
        #if DEBUG || MEDIR
        if UserDefaults.standard.bool(forKey: "sinPermisos") { return }
        #endif
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await schedule(agenda)
    }
    func schedule(_ agenda: Agenda) async {
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let plan = NoticePlan.make(agenda, now: Place.now, Place.calendar), wanted = Set(plan.map(\.id))
        // A file that began again does not know the notices there were: it adds its own and takes none away.
        if agenda.lost != true {
            let stale = await center.pendingNotificationRequests().map(\.identifier).filter { !wanted.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        for notice in plan {
            let content = UNMutableNotificationContent()
            content.title = notice.title; content.body = notice.body; content.sound = .default
            if let offer = notice.offer, let data = try? JSONEncoder().encode(offer) { content.categoryIdentifier = "regalo"; content.userInfo = ["tarea": data] }
            let when = DateComponents(year: notice.day.year, month: notice.day.month, day: notice.day.day, hour: notice.minutes / 60, minute: notice.minutes % 60)
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == "si", let data = response.notification.request.content.userInfo["tarea"] as? Data,
              let task = try? JSONDecoder().decode(TaskEntry.self, from: data) else { return }
        do {
            _ = try Place.store.update { a in if a.task(task.id) == nil { a.tasks.insert(task, at: 0) } }
            Place.changed()
        } catch {
            // Not kept: it is said, with the same button to try again, or the task would be lost in silence.
            guard let content = response.notification.request.content.mutableCopy() as? UNMutableNotificationContent else { return }
            content.title = "No se ha podido apuntar"; content.body = task.title
            try? await center.add(UNNotificationRequest(identifier: response.notification.request.identifier, content: content, trigger: nil))
        }
    }
}
