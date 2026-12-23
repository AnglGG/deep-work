import CalendarDomain
import Foundation

/// «Unirse» on each of today's meetings with a link, in its own box; the notch has room for one, the next to begin. Only a click opens it.
extension DesktopOrganizer {
    var meetings: [CalendarEvent] { todayReading.events.filter { todayReading.kinds[$0.eventID] != "hidden" } }
    var joining: [(event: CalendarEvent, url: URL)] { CalendarMeeting.open(in: meetings, now: now()) }
    func joinMeeting() { if let next = joining.first { openURL(next.url) } }
    /// With no session running nothing ticks: one wake-up when the next meeting opens or ends.
    func followMeetings() {
        meetingWake?.invalidate(); meetingWake = nil
        guard running, let next = CalendarMeeting.nextChange(in: meetings, after: now()) else { return }
        meetingWake = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSince(now()), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
    }
}
