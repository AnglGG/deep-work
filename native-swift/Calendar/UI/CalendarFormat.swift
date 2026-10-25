import Foundation

enum CalendarFormat {
    static func duration(_ milliseconds:Double)->String {
        let minutes=Int(milliseconds/60000),hours=minutes/60,remainder=minutes%60
        return hours>0 ? "\(hours) h"+(remainder>0 ? " \(remainder)":"") : "\(minutes) min"
    }
    static func feedback(_ plan:CalendarPlan?)->String {
        switch plan?.outcome {
        case "complete":return "Bloque completado."
        case "partial":return "Avance conservado. Puedes continuar después."
        case "missed":return "No hecho. El tiempo dedicado se conserva."
        default:return (plan?.elapsedMs ?? 0)>0 ? "Tiempo guardado. Resultado pendiente de revisar.":"Sin tiempo registrado. Puedes marcar el resultado."
        }
    }
}
