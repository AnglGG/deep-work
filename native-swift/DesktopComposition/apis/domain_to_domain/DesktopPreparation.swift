import Foundation
import CalendarDomain
import SessionUI
import Sessions

public final class DesktopPreparation: SessionPreparationSource {
    let calendar: CalendarController
    init(calendar: CalendarController) { self.calendar = calendar }
    public func revalidate() throws -> PreparedSession? {
        guard let event = calendar.preparedEvent else { return nil }
        return try calendar.preparedSession(event)
    }
}
