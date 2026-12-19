import Foundation

public struct GoogleResponse {
    public let status: Int, body: Data, retryAfter: TimeInterval?
    public init(status: Int, body: Data, retryAfter: TimeInterval? = nil) {
        self.status = status; self.body = body; self.retryAfter = retryAfter
    }
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
}
// Synchronous seam: callers already run behind the CalendarBackend contract.
public protocol GoogleTransport: AnyObject {
    func send(_ request: URLRequest) throws -> GoogleResponse
}
final class URLSessionGoogleTransport: GoogleTransport {
    let session: URLSession
    init(timeout: TimeInterval = 10) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        let done = DispatchSemaphore(value: 0)
        var result: Result<GoogleResponse, Error> = .failure(CalendarFailure.unavailable("Sin respuesta de Google."))
        session.dataTask(with: request) { data, response, error in
            if let error { result = .failure(error) }
            else if let http = response as? HTTPURLResponse {
                let retryAfter = Self.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"))
                result = .success(GoogleResponse(status: http.statusCode, body: data ?? Data(), retryAfter: retryAfter))
            }
            done.signal()
        }.resume()
        done.wait()
        do { return try result.get() } catch let failure as CalendarFailure { throw failure } catch {
            throw CalendarFailure.unavailable("Google no responde; queda pendiente.")
        }
    }
    static func parseRetryAfter(_ header: String?) -> TimeInterval? {
        guard let raw = header?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if let seconds = TimeInterval(raw), seconds >= 0 { return seconds }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = formatter.date(from: raw) { return max(0, date.timeIntervalSinceNow) }
        return nil
    }
}
