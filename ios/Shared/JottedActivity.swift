import ActivityKit
import AppIntents
import Foundation
import OSLog
import PhoneCore
import UserNotifications

/// What has just been written down, on the lock screen for a moment: to see that it is there, and to take it back.
struct JottedActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var items: [Jotted], count: Int, undone = false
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
/// «Deshacer» without opening anything: only what was written that time.
struct UndoJottedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Quitar lo recién apuntado"
    static let isDiscoverable = false
    static let key = "apuntado-ahora", undone = "apuntado-deshecho"
    func perform() async throws -> some IntentResult {
        guard let kept = Place.shared?.data(forKey: Self.key).flatMap({ try? JSONDecoder().decode(JottedUndo.self, from: $0) }) else { return .result() }
        let agenda = try Place.store.update { kept.apply(to: &$0) }
        Place.shared?.removeObject(forKey: Self.key); Place.shared?.set(kept.made, forKey: Self.undone)
        for card in Activity<JottedActivity>.activities {
            var state = card.content.state; state.undone = true
            await card.end(ActivityContent(state: state, staleDate: nil, relevanceScore: 100), dismissalPolicy: .after(.now.addingTimeInterval(4)))
        }
        await BlockActivity.sync(agenda); Place.changed(); await Place.deliver(); await Place.notices()
        return .result()
    }
}
