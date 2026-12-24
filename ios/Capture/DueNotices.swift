import PhoneCore
import UserNotifications

/// «Hecha» and «Mañana» on a notice that speaks of a single thing, without opening the app. Of several: no buttons, and it opens the list.
extension Notices {
    static var due: [UNNotificationCategory] {
        let done = UNNotificationAction(identifier: DueAnswer.done.rawValue, title: "Hecha"), tomorrow = UNNotificationAction(identifier: DueAnswer.tomorrow.rawValue, title: "Mañana")
        return [UNNotificationCategory(identifier: "vence", actions: [done, tomorrow], intentIdentifiers: []), UNNotificationCategory(identifier: "entrega", actions: [done], intentIdentifiers: [])]
    }
    func settle(_ action: String, _ content: UNNotificationContent) async throws {
        if action == UNNotificationDefaultActionIdentifier, (content.userInfo["cosas"] as? [String])?.count ?? 0 > 1 { return list() }
        guard let answer = DueAnswer(rawValue: action), let thing = (content.userInfo["cosa"] as? Data).flatMap({ try? JSONDecoder().decode(DueThing.self, from: $0) }) else { return }
        try await reply.settle(thing, answer) { Place.changed(); await schedule() }
    }
}
