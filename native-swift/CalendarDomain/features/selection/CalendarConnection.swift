import Foundation

extension CalendarController {
    public func handleChange(_ reason: CalendarChange) { refresh(); onChange(reason) }
    public func connect(ask: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        let finish: () -> Void = { [weak self] in
            guard let self else { return }
            do {
                guard permission == .fullAccess else { throw CalendarFailure.permission }
                calendars = try service.calendars()
                let writable = calendars.filter(\.writable)
                let previous = settings.destination
                let google = writable.first { $0.source.lowercased().contains("google") || $0.source.lowercased().contains("gmail") }
                let fallback=writable.first(where: \.isDefault) ?? writable.first
                guard let choice = writable.first(where: { $0.id == previous }) ?? (previous.isEmpty ? google ?? fallback : fallback)
                else { throw CalendarFailure.unavailable("No hay calendarios editables.") }
                try configure(enabled: true, destination: choice.id)
                refresh(); completion(.success(()))
            } catch { completion(.failure(error)) }
        }
        if ask && permission == .unknown { service.requestPermission { _ in finish() } }
        else { finish() }
    }
}
