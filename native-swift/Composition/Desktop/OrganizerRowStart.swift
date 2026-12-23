import Foundation
import CalendarDomain

/// ▶ on a column row while a block's session is open: the task becomes that block's active task (the same path as
/// dropping it on the block, `focusDrop(_:inBlock:)`): it joins the block, a paused session resumes and no second
/// session starts. With no session, or one not started from a block, ▶ keeps starting a session (`startTask`).
extension DesktopOrganizer {
    /// The block the open session was started from, while the calendar still has it — whatever day is on screen.
    var runningBlock: CalendarEvent? {
        guard let session = openSession, let id = sessionBlock(session) else { return nil }
        return event(id) ?? todayEvents.first { $0.eventID == id } ?? googleCache.first { $0.eventID == id }
    }

    /// True when ▶ switched the running block's task instead of starting a session.
    func switchToTask(_ id: String) -> Bool {
        guard let block = runningBlock, tasks.item(id: id) != nil else { return false }
        stillHere()
        if blockMinutes(block) != nil { focusDrop(id, inBlock: block) } else { switchFocus(to: id) }
        return true
    }
}
