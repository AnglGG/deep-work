import Foundation

/// Calendar service backed by the Google API (single writer) plus read-only EventKit calendars of
/// other accounts. Permission is "full access" once Google is connected; connecting is `GoogleSignIn`.
public func makeGoogleCalendarService(store: any GoogleCredentialStore = KeychainGoogleCredentialStore(),
                                      transport: (any GoogleTransport)? = nil,
                                      local: (() -> (any CalendarBackend)?)? = nil,
                                      signIn: ((@escaping (CalendarPermission) -> Void) -> Void)? = nil,
                                      pollInterval: TimeInterval? = 30, background: Bool = false,
                                      cacheDirectory: URL? = nil,
                                      adaptive: Bool = false,
                                      coalesceDelay: TimeInterval = 0, names: URL? = nil, clock: @escaping () -> Date = Date.init) -> EventKitCalendarService {
    let session = GoogleSession(store: store, transport: transport ?? URLSessionGoogleTransport(), clock: clock)
    let service = EventKitCalendarService(
        authorization: { session.permission },
        // Asked for only when there is no access, or the keychain has been silent for too long.
        request: { completion in if let signIn { signIn(completion) } else { completion(session.permission) } },
        makeBackend: {
            let google = GoogleCalendarBackend(session: session, outboxDirectory: cacheDirectory)
            google.loadsInBackground = background
            google.coalesceDelay = coalesceDelay
            if let cacheDirectory { google.restore(from: GoogleCalendarCache(directory: cacheDirectory)) }
            if let pollInterval { google.startPolling(interval: pollInterval, adaptive: adaptive) }
            let names = names ?? cacheDirectory?.appendingPathComponent(CombinedCalendarBackend.names)
            if let local { return CombinedCalendarBackend(google: google, local: local(), names: names) }
            guard EventKitCalendarService.systemPermission() == .fullAccess else {
                BackgroundCalendars.clear(cacheDirectory)
                return CombinedCalendarBackend(google: google, local: nil, names: names)
            }
            let file = cacheDirectory?.appendingPathComponent(BackgroundCalendars.name)
            return CombinedCalendarBackend(google: google, local: BackgroundCalendars(file: file, clock: clock, permitted: { EventKitCalendarService.systemPermission() == .fullAccess }) { EventKitBackend() }, names: names)
        })
    service.signsIn = true
    session.onSilence = { [weak service] in DispatchQueue.main.asyncAfter(deadline: .now() + GoogleSession.patience + 1) { service?.changed() } }
    return service
}

/// Without an account nothing saved stays, unless a write still waits. A keychain that does not answer is not «no account».
func forgetCopies(in directory: URL, access: GoogleAccess) {
    guard access == .absent, GoogleCalendarOutbox(directory: directory).isEmpty else { return }
    GoogleCalendarCache(directory: directory).clear()
    GoogleCalendarOutbox(directory: directory).clear()
    BackgroundCalendars.clear(directory)
    try? FileManager.default.removeItem(at: directory.appendingPathComponent(CombinedCalendarBackend.names))
}

/// Production entry: Google is used once the OAuth client file exists (kept outside Git) or a
/// connection is already stored; otherwise nil and the app keeps the EventKit service.
/// "Solicitar acceso" opens Google's consent page through `open` (the user's browser).
/// `cacheDirectory` keeps the last calendars, syncTokens and outbox on disk; without a connection it is cleared.
public func makeGoogleCalendarService(clientFile: URL, cacheDirectory: URL? = nil, open: @escaping (URL) -> Void) -> EventKitCalendarService? {
    let store = KeychainGoogleCredentialStore()
    let client = GoogleClient.load(from: clientFile)
    if let cacheDirectory { forgetCopies(in: cacheDirectory, access: store.read()) }
    guard client != nil || store.read() != .absent else { return nil }
    var active: GoogleSignIn?
    return makeGoogleCalendarService(store: store, signIn: { completion in
        guard let client else { completion(.unknown); return }
        active?.cancel()
        let flow = GoogleSignIn(client: client, store: store); active = flow
        flow.start(open: open) { result in
            active = nil
            // The copy of another account goes at once, not with the next save: closed before it, it would be shown as this one's.
            if case .success = result, let cacheDirectory { _ = GoogleCalendarCache(directory: cacheDirectory).load(account: store.load()?.account ?? "") }
            if case .failure = result { completion(.unknown) } else { completion(.fullAccess) }
        }
    }, pollInterval: 30, background: true, cacheDirectory: cacheDirectory, adaptive: true, coalesceDelay: 0.08)
}
