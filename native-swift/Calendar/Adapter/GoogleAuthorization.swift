import Foundation
import Network
import Security

public struct GoogleClient: Codable, Equatable, Sendable {
    public let clientID: String, clientSecret: String
    public init(clientID: String, clientSecret: String) { self.clientID = clientID; self.clientSecret = clientSecret }
    /// Desktop OAuth client kept outside Git (`google-oauth-client.json`, Google's "installed" download format).
    public static func load(from url: URL) -> GoogleClient? {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let installed = root["installed"] as? [String: Any],
              let id = installed["client_id"] as? String, let secret = installed["client_secret"] as? String else { return nil }
        return GoogleClient(clientID: id, clientSecret: secret)
    }
}
public struct GoogleCredentials: Codable, Equatable, Sendable {
    public var client: GoogleClient, refreshToken: String, account: String
    public init(client: GoogleClient, refreshToken: String, account: String) {
        self.client = client; self.refreshToken = refreshToken; self.account = account
    }
}
/// «There is no account» is known only when the keychain says so: one that does not answer (locked, just turned on, access
/// denied) says nothing, and what is saved of the calendar stays.
public enum GoogleAccess: Equatable, Sendable { case granted(GoogleCredentials), absent, unreadable }
public protocol GoogleCredentialStore: AnyObject {
    func read() -> GoogleAccess
    func save(_ value: GoogleCredentials) throws
    func remove()
}
extension GoogleCredentialStore {
    func load() -> GoogleCredentials? { if case let .granted(value) = read() { value } else { nil } }
}
/// The app's own keychain item; reading an item it created never prompts. Only this store writes it, so after the
/// first successful read the value is kept in memory: the calendar asks for it on every query, poll and cache write.
public final class KeychainGoogleCredentialStore: GoogleCredentialStore {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "Deep Work · Google Calendar", kSecAttrAccount as String: "oauth"]
    private let lock = NSLock()
    /// nil: not known yet (never read, or the read failed): the next read asks again.
    private var known: GoogleAccess?
    /// When it last did not answer: every query of the calendar asks, and it is not asked again for two seconds.
    private var silent = Date.distantPast
    public init() {}
    public func read() -> GoogleAccess {
        if let known = lock.withLock({ known ?? (abs(silent.timeIntervalSinceNow) < 2 ? .unreadable : nil) }) { return known }
        var item: CFTypeRef?
        var search = query; search[kSecReturnData as String] = true; search[kSecMatchLimit as String] = kSecMatchLimitOne
        let answer = Self.access(SecItemCopyMatching(search as CFDictionary, &item), item as? Data)
        if case .granted = answer { return lock.withLock { if known == nil { known = answer }; return known! } }
        if answer == .unreadable { lock.withLock { silent = Date() } }
        return answer
    }
    static func access(_ status: OSStatus, _ data: Data?) -> GoogleAccess {
        switch status {
        case errSecSuccess: data.flatMap { try? JSONDecoder().decode(GoogleCredentials.self, from: $0) }.map { .granted($0) } ?? .absent
        case errSecItemNotFound: .absent
        default: .unreadable
        }
    }
    public func save(_ value: GoogleCredentials) throws {
        let data = try JSONEncoder().encode(value)
        lock.lock(); defer { lock.unlock() }
        SecItemDelete(query as CFDictionary); known = .absent
        var add = query; add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw CalendarFailure.unavailable("No se pudo guardar el acceso a Google.") }
        known = .granted(value)
    }
    public func remove() { lock.withLock { SecItemDelete(query as CFDictionary); known = .absent } }
}

/// Access tokens live only in memory; the refresh token stays in the credential store.
final class GoogleSession {
    static let scopes = "https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.calendarlist.readonly"
    let store: any GoogleCredentialStore, transport: any GoogleTransport, clock: () -> Date
    var access: (token: String, expires: Date)?
    init(store: any GoogleCredentialStore, transport: any GoogleTransport, clock: @escaping () -> Date = Date.init) {
        self.store = store; self.transport = transport; self.clock = clock
    }
    var connected: Bool { store.read() != .absent }
    /// With the keychain silent the last day stays on screen. Past a minute it is no longer true that all is well: it is said as when
    /// Google asks to sign in again, with the same way out, and signing in writes the account anew.
    static let patience: TimeInterval = 60
    private let waiting = NSLock()
    private var silentSince: Date?
    /// The minute began: whoever shows the calendar looks again when it is over.
    var onSilence: () -> Void = {}
    var permission: CalendarPermission {
        let access = store.read(), now = clock()
        guard access == .unreadable else { waiting.withLock { silentSince = nil }; return access == .absent ? .unknown : .fullAccess }
        let (since, first) = waiting.withLock { () -> (Date, Bool) in
            if let silentSince { return (silentSince, false) }
            silentSince = now; return (now, true)
        }
        if first { onSilence() }
        return now.timeIntervalSince(since) < Self.patience ? .fullAccess : .unknown
    }
    /// The saved calendar's account, while the keychain does not say which it is.
    var savedAccount = ""
    var account: String { store.load()?.account ?? savedAccount }
    let lock = NSLock()
    /// Serialized: polling and writes may refresh at the same time.
    func token() throws -> String {
        lock.lock(); defer { lock.unlock() }
        let credentials: GoogleCredentials
        switch store.read() {
        case let .granted(value): credentials = value
        case .absent: access = nil; throw CalendarFailure.permission
        case .unreadable: throw CalendarFailure.unavailable("El llavero del Mac no responde; se vuelve a intentar.")
        }
        if let access, access.expires > clock().addingTimeInterval(60) { return access.token }
        let response = try transport.send(Self.form("https://oauth2.googleapis.com/token", [
            "client_id": credentials.client.clientID, "client_secret": credentials.client.clientSecret,
            "refresh_token": credentials.refreshToken, "grant_type": "refresh_token"]))
        let json = response.json
        if response.status == 400 || response.status == 401 {
            if json["error"] as? String == "invalid_grant" { store.remove(); access = nil; throw CalendarFailure.permission }
        }
        guard response.status == 200, let token = json["access_token"] as? String else {
            throw CalendarFailure.unavailable("Google no ha renovado el acceso; queda pendiente.")
        }
        access = (token, clock().addingTimeInterval(json["expires_in"] as? Double ?? 3000))
        return token
    }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        var signed = request
        signed.setValue("Bearer " + (try token()), forHTTPHeaderField: "Authorization")
        let response = try transport.send(signed)
        guard response.status == 401 else { return response }
        lock.lock(); access = nil; lock.unlock()
        signed.setValue("Bearer " + (try token()), forHTTPHeaderField: "Authorization")
        return try transport.send(signed)
    }
    static func form(_ url: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!); request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents(); components.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return request
    }
}

/// Loopback OAuth for an installed client: the browser returns the code to 127.0.0.1 on a free port.
public final class GoogleSignIn {
    let client: GoogleClient, store: any GoogleCredentialStore, transport: any GoogleTransport
    let state = UUID().uuidString
    var listener: NWListener?
    public init(client: GoogleClient, store: any GoogleCredentialStore) {
        self.client = client; self.store = store; transport = URLSessionGoogleTransport()
    }
    /// `open` shows the consent page (the user's browser); `completion` runs on the main queue.
    public func start(open: @escaping (URL) -> Void, completion: @escaping (Result<String, Error>) -> Void) {
        do {
            let listener = try NWListener(using: .tcp, on: .any); self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection, completion: completion) }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, case .ready = state, let port = listener.port?.rawValue else { return }
                DispatchQueue.main.async { open(self.consentURL(port: port)) }
            }
            listener.start(queue: .global(qos: .userInitiated))
        } catch { completion(.failure(error)) }
    }
    public func cancel() { listener?.cancel(); listener = nil }
    func consentURL(port: UInt16) -> URL {
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(port)"), URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: GoogleSession.scopes), URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"), URLQueryItem(name: "state", value: state)]
        return components.url!
    }
    func accept(_ connection: NWConnection, completion: @escaping (Result<String, Error>) -> Void) {
        connection.start(queue: .global(qos: .userInitiated))
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let line = String(decoding: data, as: UTF8.self).split(separator: "\r\n").first else { connection.cancel(); return }
            let path = line.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: "http://127.0.0.1" + path)?.queryItems ?? []
            let code = items.first { $0.name == "code" }?.value, state = items.first { $0.name == "state" }?.value
            guard let code, state == self.state, let port = self.listener?.port?.rawValue else {
                self.reply(connection, "No se pudo conectar Google. Vuelve a Deep Work."); return
            }
            let result = Result { try self.exchange(code: code, port: port) }
            self.reply(connection, (try? result.get()) == nil ? "No se pudo conectar Google. Vuelve a Deep Work." : "Google conectado. Ya puedes volver a Deep Work.")
            self.cancel()
            DispatchQueue.main.async { completion(result) }
        }
    }
    func reply(_ connection: NWConnection, _ text: String) {
        let body = "<!doctype html><meta charset=utf-8><p style=\"font:16px -apple-system;margin:40px\">\(text)</p>"
        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
    func exchange(code: String, port: UInt16) throws -> String {
        let response = try transport.send(GoogleSession.form("https://oauth2.googleapis.com/token", [
            "code": code, "client_id": client.clientID, "client_secret": client.clientSecret,
            "redirect_uri": "http://127.0.0.1:\(port)", "grant_type": "authorization_code"]))
        guard response.status == 200, let refresh = response.json["refresh_token"] as? String,
              let access = response.json["access_token"] as? String else { throw CalendarFailure.permission }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList/primary")!)
        request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
        let account = try transport.send(request).json["id"] as? String ?? ""
        try store.save(GoogleCredentials(client: client, refreshToken: refresh, account: account))
        return account
    }
}
