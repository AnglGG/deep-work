import ActivityKit
import AppIntents
import Foundation
import OSLog
import PhoneCore
import UserNotifications

/// What has just been written down, on the lock screen for a moment: to see that it is there. Touched, the app opens there, with «Deshacer».
struct JottedActivity: ActivityAttributes {
    /// Where it is kept how to take back what it says, and what opens the app there.
    static let key = "apuntado-ahora", link = URL(string: "deepwork://apuntado")!
    struct ContentState: Codable, Hashable {
        var items: [Jotted], count: Int
        /// While it is being said: what has its line already, what is being said, and how loud.
        var hearing: Hearing?
        /// Something that went wrong, in its place.
        var word: String?
    }
    struct Hearing: Codable, Hashable { var done: [String], now: String; var tone: Jotted?; var level: [Double] }

    @MainActor static func listen(done: [String], now: String, tone: Jotted?, level: [Double]) { put(ContentState(items: [], count: 0, hearing: Hearing(done: Array(done.suffix(3)), now: now, tone: tone, level: level))) }
    @MainActor static func said(_ items: [Jotted]) async { put(ContentState(items: Array(items.prefix(4)), count: items.count)); await aloud(items.count == 1 ? "\(items[0].title). \(items[0].said)" : "\(items.count) cosas apuntadas"); await leave(after: 12) }
    @MainActor static func tell(_ word: String) async { put(ContentState(items: [], count: 0, word: word)); await aloud(word); await leave(after: 5) }
    /// With the live activities off there is nowhere to see it: then a notice says it.
    @MainActor private static func aloud(_ word: String) async {
        guard !ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = UNMutableNotificationContent(); content.body = word
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "apuntado-hablando", content: content, trigger: nil))
    }
    @MainActor private static func put(_ state: ContentState) {
        // With a block running there are two cards, and iOS keeps one behind the other: this one goes in front for the moment it is there.
        let content = ActivityContent(state: state, staleDate: nil, relevanceScore: 100)
        if let card = Activity<JottedActivity>.activities.first(where: { $0.activityState == .active }) { Task { await card.update(content) } }
        else if ActivityAuthorizationInfo().areActivitiesEnabled {
            do { _ = try Activity.request(attributes: JottedActivity(), content: content) } catch { Logger(subsystem: "local.angel.deepwork", category: "apuntado").error("\(error, privacy: .public)") }
        }
    }

    /// Asked for while the app is still in front: from the back iOS does not let it. It is not seen until it leaves.
    @MainActor static func show(_ items: [Jotted]) {
        guard !items.isEmpty else { return }
        put(ContentState(items: Array(items.prefix(4)), count: items.count))
    }
    /// It goes by itself: a minute, or at once if one is back in the app.
    static func leave(after seconds: TimeInterval) async {
        for card in Activity<JottedActivity>.activities { await card.end(card.content, dismissalPolicy: seconds > 0 ? .after(.now.addingTimeInterval(seconds)) : .immediate) }
    }
}
