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
                                      coalesceDelay: TimeInterval = 0) -> EventKitCalendarService {
    let session = GoogleSession(store: store, transport: transport ?? URLSessionGoogleTransport())
    let service = EventKitCalendarService(
        authorization: { store.read() != .absent ? .fullAccess : .unknown },
        request: { completion in
            if store.read() == .absent, let signIn { signIn(completion) } else { completion(store.read() != .absent ? .fullAccess : .unknown) }
        },
        makeBackend: {
            let google = GoogleCalendarBackend(session: session, outboxDirectory: cacheDirectory)
            google.loadsInBackground = background
            google.coalesceDelay = coalesceDelay
            if let cacheDirectory { google.restore(from: GoogleCalendarCache(directory: cacheDirectory)) }
            if let pollInterval { google.startPolling(interval: pollInterval, adaptive: adaptive) }
            let other = local.map { $0() } ?? (EventKitCalendarService.systemPermission() == .fullAccess ? EventKitBackend() : nil)
            return CombinedCalendarBackend(google: google, local: other)
        })
    service.signsIn = true
    return service
}

/// Production entry: Google is used once the OAuth client file exists (kept outside Git) or a
/// connection is already stored; otherwise nil and the app keeps the EventKit service.
/// "Solicitar acceso" opens Google's consent page through `open` (the user's browser).
/// `cacheDirectory` keeps the last calendars, syncTokens and outbox on disk; without a connection it is cleared.
public func makeGoogleCalendarService(clientFile: URL, cacheDirectory: URL? = nil, open: @escaping (URL) -> Void) -> EventKitCalendarService? {
    let store = KeychainGoogleCredentialStore()
    let client = GoogleClient.load(from: clientFile)
    if store.read() == .absent, let cacheDirectory, GoogleCalendarOutbox(directory: cacheDirectory).isEmpty {
        GoogleCalendarCache(directory: cacheDirectory).clear()
        GoogleCalendarOutbox(directory: cacheDirectory).clear()
    }
    guard client != nil || store.read() != .absent else { return nil }
    var active: GoogleSignIn?
    return makeGoogleCalendarService(store: store, signIn: { completion in
        guard let client else { completion(.unknown); return }
        active?.cancel()
        let flow = GoogleSignIn(client: client, store: store); active = flow
        flow.start(open: open) { result in
            active = nil
            if case .failure = result { completion(.unknown) } else { completion(.fullAccess) }
        }
    }, pollInterval: 30, background: true, cacheDirectory: cacheDirectory, adaptive: true, coalesceDelay: 0.08)
}
