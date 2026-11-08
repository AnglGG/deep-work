import Foundation

/// Request line and headers of one HTTP/1.1 request; header names lowercased, duplicates rejected.
struct HTTPHead {
    let method: String, path: String, headers: [String: String]

    static let terminator = Data("\r\n\r\n".utf8)

    init?(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var lines = text.components(separatedBy: "\r\n")
        let request = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard request.count == 3, request[2] == "HTTP/1.1" || request[2] == "HTTP/1.0", !request[0].isEmpty, request[1].hasPrefix("/") else { return nil }
        var headers: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].lowercased()
            guard !name.isEmpty, !name.contains(" "), headers[name] == nil else { return nil }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        method = String(request[0])
        path = String(request[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        self.headers = headers
    }
}

struct HTTPResponse: Equatable {
    var status: Int, headers: [(String, String)] = [], body = Data()

    static func == (a: HTTPResponse, b: HTTPResponse) -> Bool { a.status == b.status && a.body == b.body }

    static func json(_ status: Int, _ body: Data) -> HTTPResponse {
        HTTPResponse(status: status, headers: [("Content-Type", "application/json")], body: body)
    }

    /// Transport-level refusal with a small JSON-RPC style body so clients can show a reason.
    static func refusal(_ status: Int, _ message: String, headers: [(String, String)] = []) -> HTTPResponse {
        let body = JSONValue.data(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32000, "message": message]])
        return HTTPResponse(status: status, headers: [("Content-Type", "application/json")] + headers, body: body)
    }

    var data: Data {
        var head = "HTTP/1.1 \(status) \(Self.reason[status] ?? "Error")\r\n"
        for (name, value) in headers + [("Content-Length", String(body.count)), ("Cache-Control", "no-store"), ("Connection", "close")] {
            head += name + ": " + value + "\r\n"
        }
        return Data((head + "\r\n").utf8) + body
    }

    static let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                         405: "Method Not Allowed", 406: "Not Acceptable", 408: "Request Timeout", 411: "Length Required",
                         413: "Content Too Large", 415: "Unsupported Media Type", 429: "Too Many Requests",
                         431: "Request Header Fields Too Large", 500: "Internal Server Error", 501: "Not Implemented"]
}

/// Equal-length byte comparison whose time does not depend on where the inputs differ.
func constantTimeEqual(_ provided: String, _ expected: String) -> Bool {
    let a = Array(provided.utf8), b = Array(expected.utf8)
    var difference: UInt8 = a.count == b.count ? 0 : 1
    for index in 0..<b.count { difference |= b[index] ^ (index < a.count ? a[index] : 0) }
    return difference == 0
}
