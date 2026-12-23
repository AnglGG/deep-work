import Foundation
import RoutinesDomain

func dayChecks(_ checks: Checks) throws {
    let madrid = calendar("Europe/Madrid")
    try checks.check("The key is the local day, not UTC's", RoutineDays.key(instant("2026-11-08T23:30:00Z"), madrid) == "2026-11-09")
    try checks.check("A key gives back the start of its local day, also when the clocks change",
        RoutineDays.date("2026-11-09", madrid) == instant("2026-11-08T23:00:00Z") && RoutineDays.date("2026-10-25", madrid) == instant("2026-10-24T22:00:00Z"))
    try checks.check("Impossible or malformed days are refused", ["2026-02-30", "2026-2-3", "hoy", "2026-11"].allSatisfy { RoutineDays.date($0, madrid) == nil })
    try checks.check("Monday is 1 and Sunday 7", RoutineDays.isoWeekday(instant("2026-11-09T12:00:00Z"), madrid) == 1 && RoutineDays.isoWeekday(instant("2026-11-15T12:00:00Z"), madrid) == 7)
}
