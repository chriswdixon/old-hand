import Foundation

public struct Request {
    public var method: String
    public var path: String
    /// Lowercased names.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method; self.path = path; self.headers = headers; self.body = body
    }
}

public enum ParseResult {
    case incomplete
    case complete(Request, consumed: Int)
    case invalid(status: Int)
}

/// Just enough HTTP/1.1 for one small app: no chunked bodies, no pipelining tricks, hard size limits.
public enum HTTPParser {
    static let maxHead = 16 * 1024
    static let maxBody = 1024 * 1024

    public static func parse(_ buffer: Data) -> ParseResult {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return buffer.count > maxHead ? .invalid(status: 431) : .incomplete
        }
        let headLength = end.lowerBound - buffer.startIndex
        guard headLength <= maxHead else { return .invalid(status: 431) }
        guard let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else {
            return .invalid(status: 400)
        }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard start.count == 3, start[2].hasPrefix("HTTP/1."), start[1].hasPrefix("/") else { return .invalid(status: 400) }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return .invalid(status: 400) }
            let name = line[..<colon].lowercased()
            guard !name.contains(where: { $0.isWhitespace }) else { return .invalid(status: 400) }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if headers[name] != nil && ["content-length", "host", "origin"].contains(name) { return .invalid(status: 400) }
            headers[name] = value
        }
        guard headers["transfer-encoding"] == nil else { return .invalid(status: 501) }

        var length = 0
        if let text = headers["content-length"] {
            guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return .invalid(status: 400) }
            guard let parsed = Int(text), parsed <= maxBody else { return .invalid(status: 413) }
            length = parsed
        }
        guard buffer.endIndex - end.upperBound >= length else { return .incomplete }
        let body = Data(buffer[end.upperBound..<(end.upperBound + length)])
        let path = String(start[1].prefix { $0 != "?" })
        return .complete(Request(method: String(start[0]), path: path, headers: headers, body: body),
                         consumed: headLength + 4 + length)
    }
}

public struct Response {
    public var status: Int
    public var type: String
    public var body: Data

    public init(status: Int = 200, type: String = "application/json", body: Data = Data()) {
        self.status = status; self.type = type; self.body = body
    }

    public static func json<T: Encodable>(_ value: T, status: Int = 200) -> Response {
        Response(status: status, body: (try? JSONEncoder().encode(value)) ?? Data("{}".utf8))
    }

    public static func error(_ status: Int, _ message: String) -> Response {
        json(["error": message], status: status)
    }

    static let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                          405: "Method Not Allowed", 413: "Payload Too Large", 422: "Unprocessable Entity",
                          431: "Request Header Fields Too Large", 500: "Internal Server Error", 501: "Not Implemented"]

    public func serialized(keepAlive: Bool, includeBody: Bool = true) -> Data {
        let head = [
            "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Status")",
            "Content-Type: \(type)",
            "Content-Length: \(body.count)",
            "Cache-Control: no-store",
            "X-Content-Type-Options: nosniff",
            "X-Frame-Options: DENY",
            "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; media-src data:; connect-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'",
            "Connection: \(keepAlive ? "keep-alive" : "close")",
        ].joined(separator: "\r\n") + "\r\n\r\n"
        return Data(head.utf8) + (includeBody ? body : Data())
    }
}
