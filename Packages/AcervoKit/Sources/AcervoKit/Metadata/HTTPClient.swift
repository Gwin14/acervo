import Foundation

public struct HTTPResponse: Sendable {
    public var data: Data
    public var url: URL
    public var status: Int
    public var contentType: String
    public var headers: [String: String]
}

public enum HTTPError: Error, Sendable { case status(Int), tooLarge, notHTTP }

public struct HTTPClient: Sendable {
    public static let shared = HTTPClient()

    /// Same shape Safari sends, so sites answer with their regular page.
    public static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15"

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session { self.session = session; return }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 60
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 64 << 20)
        self.session = URLSession(configuration: config)
    }

    public func get(_ url: URL, accept: String? = nil, headers: [String: String] = [:], limit: Int = 12 << 20) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept ?? "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue(Self.languageHeader, forHTTPHeaderField: "Accept-Language")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
        guard data.count <= limit else { throw HTTPError.tooLarge }
        var flat: [String: String] = [:]
        for (k, v) in http.allHeaderFields { flat["\(k)".lowercased()] = "\(v)" }
        return HTTPResponse(data: data, url: http.url ?? url, status: http.statusCode,
                            contentType: flat["content-type"]?.lowercased() ?? "", headers: flat)
    }

    public func json<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        let r = try await get(url, accept: "application/json")
        guard (200..<300).contains(r.status) else { throw HTTPError.status(r.status) }
        return try JSONDecoder().decode(T.self, from: r.data)
    }

    public func jsonObject(from url: URL) async throws -> Any {
        let r = try await get(url, accept: "application/json")
        guard (200..<300).contains(r.status) else { throw HTTPError.status(r.status) }
        return try JSONSerialization.jsonObject(with: r.data)
    }

    static var languageHeader: String {
        let langs = Locale.preferredLanguages.prefix(3)
        return langs.enumerated().map { $0.offset == 0 ? $0.element : "\($0.element);q=0.\(9 - $0.offset)" }.joined(separator: ", ")
    }
}

extension HTTPResponse {
    /// Decodes the body honoring the header charset, then the meta tag.
    public var html: String {
        if let name = Self.charset(in: contentType), let s = Self.decode(data, charset: name) { return s }
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        if let name = Self.charset(in: head.lowercased()), let s = Self.decode(data, charset: name) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    private static func charset(in s: String) -> String? {
        guard let r = s.range(of: "charset=") else { return nil }
        let value = s[r.upperBound...].drop { $0 == "\"" || $0 == "'" || $0 == " " }
            .prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return value.isEmpty ? nil : String(value)
    }

    private static func decode(_ data: Data, charset: String) -> String? {
        if charset == "utf-8" || charset == "utf8" { return String(decoding: data, as: UTF8.self) }
        let cf = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String(data: data, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)))
    }
}
