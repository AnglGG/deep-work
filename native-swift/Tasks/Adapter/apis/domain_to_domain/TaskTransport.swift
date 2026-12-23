import Foundation

/// HTTP boundary, injected so tests stub every request.
public protocol TaskTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTaskTransport: TaskTransport {
    private static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }()
    let session: URLSession
    public init(session: URLSession? = nil) { self.session = session ?? Self.defaultSession }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TaskSourceError.network("no HTTP response") }
            return (data, http)
        } catch let error as URLError {
            // Before there is a connection nothing has gone out.
            if [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff].contains(error.code) {
                throw TaskSourceError.unsent("URLError \(error.code.rawValue)")
            }
            throw TaskSourceError.network("URLError \(error.code.rawValue)")
        }
    }
}

enum HTTP {
    static let timeout: TimeInterval = 30

    static func request(_ url: URL, method: String, token: String, headers: [String: String] = [:], body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body
        return request
    }

    /// 2xx returns the body; 5xx/429 are retryable with `Retry-After`; any other status is a clear rejection.
    static func checked(_ data: Data, _ response: HTTPURLResponse) throws -> Data {
        let status = response.statusCode
        if (200..<300).contains(status) { return data }
        if status == 429 || status >= 500 {
            throw TaskSourceError.retryable(status: status, retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
        }
        throw TaskSourceError.rejected(status: status, message: message(data))
    }

    /// Error text from the body, shortened; never echoes request headers.
    static func message(_ data: Data) -> String {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let text = (object?["message"] ?? object?["error"]) as? String ?? String(decoding: data.prefix(200), as: UTF8.self)
        return String(text.prefix(200))
    }

    static func json(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TaskSourceError.rejected(status: 0, message: "unexpected response")
        }
        return object
    }

    /// Bodies are built from JSON-safe literals; an invalid one is a programming error caught by the tests.
    static func body(_ object: Any) -> Data { (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data() }
}
