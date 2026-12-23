#if DEBUG || MEDIR
import PhoneCore
import SwiftUI
import UserNotifications

/// «-verAvisos YES»: what iOS has of this app's notices, for the flows to read. Never in the app he uses.
struct NoticeWindow: View {
    static let on = UserDefaults.standard.bool(forKey: "verAvisos")
    @State private var text = "…"
    var body: some View {
        Text(text).font(.system(size: 6)).foregroundStyle(.gray).lineLimit(4).allowsHitTesting(false).accessibilityIdentifier("avisos-de-ios").task {
            let center = UNUserNotificationCenter.current(), clock = DateFormatter(); clock.dateFormat = "HH:mm:ss"
            while !Task.isCancelled {
                let s = await center.notificationSettings(), waiting = await center.pendingNotificationRequests(), given = await center.deliveredNotifications()
                let hours = waiting.map { ($0.content.title, ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate().map { Place.now($0) }) }.sorted { ($0.1 ?? .distantPast, $0.0) < ($1.1 ?? .distantPast, $1.0) }
                text = "permiso \(s.authorizationStatus.rawValue), cartel \(s.alertSetting.rawValue), bloqueo \(s.lockScreenSetting.rawValue), sonido \(s.soundSetting.rawValue) · esperan \(waiting.count): "
                    + hours.map { "\($0.0)=\($0.1.map { clock.string(from: $0) } ?? "ya")" }.joined(separator: "; ") + " · dados \(given.count): " + given.map(\.request.content.title).sorted().joined(separator: "; ")
                    + (Notices.refused.map { " · rechazado: " + $0 } ?? "")
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
#endif
