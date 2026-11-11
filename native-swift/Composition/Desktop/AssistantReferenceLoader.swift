import Foundation
import TasksAdapter
import AssistantDomain

/// The free chat's reference (`organizer.json` › `assistant`): Ángel's planning notes, read from disk each time the chat opens, and
/// the last two weeks' meetings from Notion, kept 15 minutes. Read-only: it never writes a file or a Notion page.
/// The first read of the meetings waits at most `wait`; a slower one finishes in the background for the next chat.
final class AssistantReferenceLoader: @unchecked Sendable {
    let notes: [(scope: String, url: URL)]
    let reader: NotionMeetingReader?
    /// nil turns the T3 Code read off (tests that do not exercise it).
    let t3: T3WorkReader?
    let unreadable: String?
    let calendar: Calendar
    let lifetime: TimeInterval, wait: TimeInterval
    private let lock = NSLock()
    private var cached: (at: Date, meetings: [AssistantMeeting])?
    private var running: Task<Result<[AssistantMeeting], Error>, Never>?

    init(_ settings: OrganizerConfiguration.Assistant, credentials: TaskCredentials,
         home: URL = FileManager.default.homeDirectoryForCurrentUser, calendar: Calendar = .current,
         transport: TaskTransport = URLSessionTaskTransport(), lifetime: TimeInterval = 15 * 60, wait: TimeInterval = 6,
         t3: T3WorkReader? = nil) {
        self.t3 = t3
        notes = settings.notes.map { note in
            let path = note.path.hasPrefix("~/") ? home.appendingPathComponent(String(note.path.dropFirst(2))).path : note.path
            return (note.scope, URL(fileURLWithPath: path))
        }
        self.calendar = calendar; self.lifetime = lifetime; self.wait = wait
        var reader: NotionMeetingReader?, unreadable: String?
        if let meetings = settings.meetings {
            switch Result(catching: { try credentials.notionToken(workspace: meetings.workspace) }) {
            case let .success(token?) where !token.isEmpty:
                reader = NotionMeetingReader(token: token, databaseID: meetings.databaseID,
                                             dateProperty: meetings.dateProperty ?? "Fecha", transport: transport)
            case .success: unreadable = "Reuniones: sin token de Notion · \(meetings.workspace) (pégalo en Ajustes)"
            case .failure: unreadable = "Reuniones: no se pudo leer el llavero"
            }
        }
        self.reader = reader; self.unreadable = unreadable
    }

    func load(_ now: Date) async -> AssistantReference {
        var reference = AssistantReference()
        for note in notes {
            if let text = try? String(contentsOf: note.url, encoding: .utf8) { reference.notes.append(AssistantNote(scope: note.scope, text: text)) }
            else { reference.missing.append("\(note.scope): no se pudo leer \(note.url.path)") }
        }
        if let unreadable { reference.missing.append(unreadable) }
        if let t3 {
            // From the start of yesterday's working day (it runs until 5:00) to now.
            let shifted = calendar.date(byAdding: .hour, value: -5, to: now) ?? now
            let from = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: shifted)) ?? now
            switch t3.threads(from: calendar.date(byAdding: .hour, value: 5, to: from) ?? from, to: now) {
            case let .success(threads): reference.threads = threads
            case .failure(.missing): break
            case .failure(.timedOut): reference.missing.append("T3 Code: la lectura tardó demasiado")
            case .failure(.unreadable): reference.missing.append("T3 Code: no se pudo leer su base de datos")
            }
        }
        guard let reader else { return reference }
        if let cached = cachedMeetings(now) { reference.meetings = cached; return reference }
        let task = start(reader, now)
        // The read is shared and outlives this wait: whichever comes first, its result or the deadline, answers.
        let first: Result<[AssistantMeeting], Error>? = await withCheckedContinuation { continuation in
            let answer = FirstAnswer(continuation)
            Task { answer.give(await task.value) }
            Task { [wait] in try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)); answer.give(nil) }
        }
        switch first {
        case let .success(meetings)?: reference.meetings = meetings
        case let .failure(error)?: reference.missing.append("Reuniones: no se pudieron leer (\(Self.describe(error)))")
        case nil: reference.missing.append("Reuniones: Notion aún no ha respondido; estarán al abrir una conversación nueva en un momento")
        }
        return reference
    }

    private func cachedMeetings(_ now: Date) -> [AssistantMeeting]? {
        lock.lock(); defer { lock.unlock() }
        guard let cached, now.timeIntervalSince(cached.at) < lifetime, now >= cached.at else { return nil }
        return cached.meetings
    }

    /// One read at a time; a success fills the cache whoever waits for it.
    private func start(_ reader: NotionMeetingReader, _ now: Date) -> Task<Result<[AssistantMeeting], Error>, Never> {
        lock.lock(); defer { lock.unlock() }
        if let running { return running }
        let today = calendar.startOfDay(for: now)
        let from = Self.day(calendar.date(byAdding: .day, value: -AssistantContext.meetingDays, to: today) ?? today, calendar)
        let to = Self.day(today, calendar)
        let task = Task { [weak self] () -> Result<[AssistantMeeting], Error> in
            let result = await Result {
                try await reader.meetings(from: from, to: to, limit: AssistantContext.meetingCount)
                    .map { AssistantMeeting(title: $0.title, day: $0.day, text: $0.text) }
            }
            self?.finish(result, at: now)
            return result
        }
        running = task
        return task
    }

    private func finish(_ result: Result<[AssistantMeeting], Error>, at now: Date) {
        lock.lock(); defer { lock.unlock() }
        running = nil
        if case let .success(meetings) = result { cached = (now, meetings) }
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func describe(_ error: Error) -> String {
        switch error as? TaskSourceError {
        case let .rejected(status, _)? where status == 401: return "token no válido"
        case let .rejected(status, _)? where status == 404: return "la conexión no tiene acceso a «Reuniones»"
        case let .rejected(status, _)?: return "Notion respondió \(status)"
        case .retryable?: return "Notion no responde ahora"
        default: return "sin conexión"
        }
    }
}

/// Resumes its continuation once, with whichever answer arrives first.
private final class FirstAnswer<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    init(_ continuation: CheckedContinuation<Value, Never>) { self.continuation = continuation }
    func give(_ value: Value) {
        lock.lock(); let waiting = continuation; continuation = nil; lock.unlock()
        waiting?.resume(returning: value)
    }
}

private extension Result where Failure == Error {
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
