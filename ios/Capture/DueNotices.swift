import PhoneCore
import UserNotifications

/// «Hecha» and «Mañana» on a notice that speaks of a single thing, without opening the app. Of several: no buttons, and it opens the list.
extension Notices {
    static var due: [UNNotificationCategory] {
        let done = UNNotificationAction(identifier: DueAnswer.done.rawValue, title: "Hecha"), tomorrow = UNNotificationAction(identifier: DueAnswer.tomorrow.rawValue, title: "Mañana")
        return [UNNotificationCategory(identifier: "vence", actions: [done, tomorrow], intentIdentifiers: []), UNNotificationCategory(identifier: "entrega", actions: [done], intentIdentifiers: [])]
    }
    /// What comes back by itself until it is done. «Luego» asks for no day.
    static var nudges: [UNNotificationCategory] {
        let done = UNNotificationAction(identifier: NudgeAnswer.done.rawValue, title: "Hecho"), later = UNNotificationAction(identifier: NudgeAnswer.later.rawValue, title: "Luego")
        return [UNNotificationCategory(identifier: "sigue", actions: [done, later], intentIdentifiers: []), UNNotificationCategory(identifier: "sigue-varias", actions: [later], intentIdentifiers: [])]
    }
    /// Those of a date still to come.
    static var ahead: [UNNotificationCategory] {
        AheadPlan.groups.map { group in UNNotificationCategory(identifier: group.id, actions: group.buttons.map { UNNotificationAction(identifier: $0.0.rawValue, title: $0.1) }, intentIdentifiers: []) }
    }
    func settle(_ action: String, _ content: UNNotificationContent) async throws {
        if let ahead = (content.userInfo["antes"] as? Data).flatMap({ try? JSONDecoder().decode(AheadOffer.self, from: $0) }) {
            guard let button = AheadButton(rawValue: action) else { if action == UNNotificationDefaultActionIdentifier { list() }; return }
            return try await reply.settle(ahead, button) { Place.changed(); await schedule() }
        }
        if let nudge = (content.userInfo["sigue"] as? Data).flatMap({ try? JSONDecoder().decode(Nudge.self, from: $0) }) {
            guard let answer = NudgeAnswer(rawValue: action) else { if action == UNNotificationDefaultActionIdentifier { UserDefaults.standard.set(true, forKey: "mas-tarde"); list() }; return }
            return try await reply.settle(nudge, answer) { Place.changed(); await schedule() }
        }
        if action == UNNotificationDefaultActionIdentifier, (content.userInfo["cosas"] as? [String])?.count ?? 0 > 1 { return list() }
        guard let answer = DueAnswer(rawValue: action), let thing = (content.userInfo["cosa"] as? Data).flatMap({ try? JSONDecoder().decode(DueThing.self, from: $0) }) else { return }
        try await reply.settle(thing, answer) { Place.changed(); await schedule() }
    }
}
