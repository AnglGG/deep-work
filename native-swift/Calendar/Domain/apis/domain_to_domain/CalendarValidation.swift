import Foundation

extension CalendarController {
    public func validateCurrent(_ expected: CalendarEvent) throws {
        refreshSchedule()
        guard schedule.status == "ready", let current = schedule.events.first(where: { $0.occurrenceKey == expected.occurrenceKey }),
              current.fingerprint == expected.fingerprint else { throw CalendarFailure.conflict("El bloque ha cambiado. Cancela y vuelve a abrirlo para revisar los cambios.") }
    }
}
