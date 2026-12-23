import Foundation

extension CalendarController {
    public func handleChange(_ reason: CalendarChange) { refresh(); onChange(reason) }
}
