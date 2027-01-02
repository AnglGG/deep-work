import CaptureDomain
import Foundation
import PhoneCore

/// Asks who understands what he says whole (`integrations/entender`). Nobody waits for it to keep his words.
@MainActor enum Sense {
    /// Which lines are read whole from now on: with somebody to read them, those that say several things or name one of his plans.
    static func ready(_ agenda: Agenda) {
        let names = agenda.sensePlans.map(\.name), there = agenda.reader != nil || invented != nil
        CaptureLines.whole = { there && CaptureSense.isWorth($0, plans: names) }
    }
    /// For the flows, that have no network: `-entiende SEGUNDOS` answers this to anything; with 0, never.
    static let invented: Double? = {
        #if DEBUG || MEDIR
        return UserDefaults.standard.object(forKey: "entiende") == nil ? nil : UserDefaults.standard.double(forKey: "entiende")
        #else
        return nil
        #endif
    }()
    static func read(_ line: String, _ agenda: Agenda) async -> CaptureSense? {
        let now = Place.now, calendar = Place.calendar
        if let invented {
            guard invented > 0 else { return nil }
            try? await Task.sleep(for: .seconds(invented))
            let day = Day(now, calendar).adding(3, calendar).description
            return CaptureSense(plans: [.init(name: "Lisboa", day: day)], events: [.init(title: "Cena en Alfama", day: day, time: "21:00", minutes: 120, plan: "Lisboa")],
                                tasks: [.init(title: "Cómo ir", plan: "Lisboa"), .init(title: "Si me quedo a dormir", plan: "Lisboa")])
        }
        let plans = agenda.sensePlans
        guard let reader = agenda.reader, let body = try? CaptureSense.question(line, now: now, calendar: calendar, plans: plans), let request = reader.request(body),
              let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return CaptureSense.answer(data, now: now, calendar: calendar, plans: plans)
    }

    // MARK: Those nobody has read yet

    /// Kept to be asked again when there is network. A day later they stay as he said them.
    private struct Left: Codable { var id: String, line: String, at: Date }
    private static let key = "por-entender"
    private static var left: [Left] {
        get { (Place.shared?.data(forKey: key)).flatMap { try? JSONDecoder().decode([Left].self, from: $0) }?.filter { $0.at > Date().addingTimeInterval(-86400) } ?? [] }
        set { if newValue.isEmpty { Place.shared?.removeObject(forKey: key) } else { Place.shared?.set(try? JSONEncoder().encode(newValue), forKey: key) } }
    }
    static func keep(_ id: String, _ line: String) { left = left.filter { $0.id != id } + [Left(id: id, line: line, at: Date())] }
    static func forget(_ id: String) { left.removeAll { $0.id == id } }
    static var waiting: [(id: String, line: String)] { left.map { ($0.id, $0.line) } }
}
