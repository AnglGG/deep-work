import AppKit

extension CalendarAgendaView {
    public func setDark(_ value: Bool) { style.dark = value; render() }
}
extension CalendarPreparationView {
    public func setDark(_ value: Bool) { style.dark = value; render() }
}
