import Foundation

/// Builds requests for one Google REST API. No auth header is set; `GoogleConnection` adds it.
struct GoogleRequests: Sendable {
    let baseURL: URL

    func request(_ method: String, _ segments: [String], query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let encoded = segments.map {
            $0.addingPercentEncoding(withAllowedCharacters: Self.segmentAllowed) ?? $0
        }
        components.percentEncodedPath = ([components.percentEncodedPath] + encoded)
            .joined(separator: "/")
        components.queryItems = query.isEmpty ? nil : query
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        return request
    }

    func withJSONBody(_ request: URLRequest, _ body: some Encodable) throws -> URLRequest {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder.google.encode(body)
        return request
    }

    static func optional(_ name: String, _ value: String?) -> [URLQueryItem] {
        value.map { [URLQueryItem(name: name, value: $0)] } ?? []
    }

    private static let segmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()
}

/// Sends requests as the signed-in user and turns Google's error bodies into errors.
final class GoogleConnection: Sendable {
    private let auth: AuthSession
    private let transport: HTTPTransport
    /// A more specific error for a 403's machine-readable reason, if the API has one.
    private let refusal: @Sendable (_ reason: String) -> (any Error)?

    init(auth: AuthSession, transport: HTTPTransport,
         refusal: @escaping @Sendable (_ reason: String) -> (any Error)? = { _ in nil }) {
        self.auth = auth
        self.transport = transport
        self.refusal = refusal
    }

    /// Sends with a bearer token; on a 401 retries exactly once with a force-refreshed token.
    func send(_ request: URLRequest) async throws -> Data {
        var (data, response) = try await perform(request, token: try await auth.accessToken())
        if response.statusCode == 401 {
            (data, response) = try await perform(request, token: try await auth.accessToken(forceRefresh: true))
        }
        guard (200..<300).contains(response.statusCode) else { throw failure(data, response.statusCode) }
        return data
    }

    /// Every item of a paged list. `request` builds the request for a page token; nil is the first page.
    func pages<Item: Decodable>(_ request: (String?) -> URLRequest) async throws -> [Item] {
        var all: [Item] = []
        var token: String?
        repeat {
            let page = try JSONDecoder.google.decode(Page<Item>.self, from: try await send(request(token)))
            all += page.items ?? []
            token = page.nextPageToken
        } while token != nil
        return all
    }

    private struct Page<Item: Decodable>: Decodable {
        var items: [Item]?
        var nextPageToken: String?
    }

    private struct ErrorEnvelope: Decodable {
        struct Info: Decodable { let reason: String? }
        struct Detail: Decodable {
            let message: String?
            let details: [Info]?
        }
        let error: Detail
    }

    private func perform(_ request: URLRequest, token: String) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await transport.send(request)
    }

    private func failure(_ data: Data, _ status: Int) -> any Error {
        let error = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error
        if status == 403, let specific = error?.details?.lazy.compactMap(\.reason).compactMap(refusal).first {
            return specific
        }
        return GoogleAPIError.http(
            status: status, message: error?.message ?? HTTPURLResponse.localizedString(forStatusCode: status))
    }
}
