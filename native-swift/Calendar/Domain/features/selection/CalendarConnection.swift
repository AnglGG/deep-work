import Foundation

extension CalendarController {
    public func handleChange(_ reason: CalendarChange) { settleRefusals(); refresh(); onChange(reason) }
}
