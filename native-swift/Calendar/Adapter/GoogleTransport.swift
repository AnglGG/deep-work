import Foundation

public struct GoogleResponse {
    public let status: Int, body: Data
    public init(status: Int, body: Data) { self.status = status; self.body = body }
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
}
// Synchronous seam: callers already run behind the synchronous CalendarBackend contract.
public protocol GoogleTransport: AnyObject {
    func send(_ request: URLRequest) throws -> GoogleResponse
}
final class URLSessionGoogleTransport: GoogleTransport {
    let session: URLSession
    init(timeout: TimeInterval = 10) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout; configuration.timeoutIntervalForResource = timeout * 2
        session = URLSession(configuration: configuration)
    }
    func send(_ request: URLRequest) throws -> GoogleResponse {
        let done = DispatchSemaphore(value: 0)
        var result: Result<GoogleResponse, Error> = .failure(CalendarFailure.unavailable("Sin respuesta de Google."))
        session.dataTask(with: request) { data, response, error in
            if let error { result = .failure(error) }
            else if let http = response as? HTTPURLResponse { result = .success(GoogleResponse(status: http.statusCode, body: data ?? Data())) }
            done.signal()
        }.resume()
        done.wait()
        do { return try result.get() } catch let failure as CalendarFailure { throw failure } catch {
            throw CalendarFailure.unavailable("Google no responde; queda pendiente.")
        }
    }
}
