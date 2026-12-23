import ActivityKit
import Foundation
import PhoneCore

/// The running block outside the app.
struct BlockActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        /// Real clock, ready for the system's timers.
        var start: Date, end: Date
        /// When it was paused, or nil.
        var paused: Date?
        /// Hours that give the colour.
        var from: Double, to: Double
    }
    var block: String

    static func state(_ block: Block) -> ContentState {
        // The pauses already pushed the end: the bar starts where the measured time would fit without them.
        let paused = block.work?.pauses.reduce(0.0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) } ?? 0
        return ContentState(title: block.title, start: Place.real(block.start.addingTimeInterval(paused)), end: Place.real(block.end),
                            paused: block.openPause.map { Place.real($0.start) }, from: block.start.hour, to: max(block.start.hour + 0.1, block.end.hour))
    }

    /// Makes the lock screen say what the agenda says: one card, or none.
    @MainActor static func sync(_ agenda: Agenda) async {
        var live = Activity<BlockActivity>.activities
        if let running = agenda.running(at: Place.now) {
            let content = ActivityContent(state: state(running), staleDate: running.openPause == nil ? Place.real(running.end) : nil)
            if let i = live.firstIndex(where: { $0.attributes.block == running.id }) {
                let card = live.remove(at: i)
                if card.content.state != content.state { await card.update(content) }
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                // Nothing waits between looking and asking, so two calls never make two cards.
                _ = try? Activity.request(attributes: BlockActivity(block: running.id), content: content)
            }
        }
        // A file that began again does not say that what was running has ended, not until the Mac's day arrives.
        for card in live where agenda.block(card.attributes.block) != nil || agenda.gone(card.attributes.block) { await card.end(nil, dismissalPolicy: .immediate) }
    }
}
