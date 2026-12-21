import Foundation

enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

/// The VAMOS REST client.
///
/// Authenticated requests carry the session JWT as a bearer token, which the API accepts without
/// a CSRF token. Unauthenticated mutating requests (sign-in, password reset) go through the CSRF
/// handshake instead. GET requests retry on transient failures; mutations are never retried.
actor APIClient {
    static let shared = APIClient()

    nonisolated let baseURL = URL(string: "https://api.vaultscope.de")!

    private let session: URLSession
    private var token: String?
    private var csrfToken: String?
    private var onUnauthorized: (@Sendable () -> Void)?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 120
        config.httpCookieAcceptPolicy = .always
        self.session = URLSession(configuration: config)
    }

    func setToken(_ token: String?) {
        self.token = token
    }

    func setUnauthorizedHandler(_ handler: (@Sendable () -> Void)?) {
        onUnauthorized = handler
    }

    var hasToken: Bool { token != nil }

    // MARK: - Typed helpers

    func request<T: Decodable & Sendable>(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String] = [:],
        body: JSONValue? = nil,
        authenticated: Bool = true
    ) async throws -> T {
        let data = try await send(method, path, query: query, body: body, authenticated: authenticated)
        return try Self.decode(T.self, from: data)
    }

    func perform(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String] = [:],
        body: JSONValue? = nil,
        authenticated: Bool = true
    ) async throws {
        _ = try await send(method, path, query: query, body: body, authenticated: authenticated)
    }

    // MARK: - Core

    func send(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String] = [:],
        body: JSONValue? = nil,
        authenticated: Bool = true
    ) async throws -> Data {
        var payload: Data?
        if let body {
            payload = try JSONEncoder().encode(body)
        }
        return try await execute(
            method, path, query: query, body: payload,
            contentType: payload == nil ? nil : "application/json",
            authenticated: authenticated
        )
    }

    /// Uploads one file as `multipart/form-data`.
    func upload(
        path: String,
        fileName: String,
        mimeType: String,
        data: Data
    ) async throws -> Data {
        let boundary = "vaultscope-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n--\(boundary)--\r\n")
        return try await execute(
            .post, path, query: [:], body: body,
            contentType: "multipart/form-data; boundary=\(boundary)",
            authenticated: true
        )
    }

    private func execute(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String],
        body: Data?,
        contentType: String?,
        authenticated: Bool
    ) async throws -> Data {
        let attempts = method == .get ? 3 : 1
        var attempt = 1
        while true {
            do {
                return try await attemptOnce(
                    method, path, query: query, body: body,
                    contentType: contentType, authenticated: authenticated, allowCSRFRefresh: true
                )
            } catch let error as APIError {
                if attempt < attempts, Self.isTransient(error) {
                    try await Task.sleep(for: .milliseconds(400 * attempt))
                    attempt += 1
                    continue
                }
                throw error
            }
        }
    }

    private func attemptOnce(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String],
        body: Data?,
        contentType: String?,
        authenticated: Bool,
        allowCSRFRefresh: Bool
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalid(String(localized: "Invalid server address."))
        }
        components.path = path
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw APIError.invalid(String(localized: "Invalid request.")) }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("VaultScope-iOS/2.0", forHTTPHeaderField: "User-Agent")
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        request.httpBody = body

        let usesBearer = authenticated && token != nil
        if usesBearer, let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let needsCSRF = method != .get && !usesBearer
        if needsCSRF, let csrf = await fetchCSRF() {
            request.setValue(csrf, forHTTPHeaderField: "x-csrf-token")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
                throw APIError.offline
            case .cancelled:
                throw CancellationError()
            default:
                throw APIError.transport(error.localizedDescription)
            }
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport(String(localized: "Invalid server response."))
        }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            if usesBearer {
                onUnauthorized?()
                throw APIError.unauthorized
            }
            throw APIError.server(status: 401, message: Self.message(from: data) ?? String(localized: "Invalid email or password."))
        case 403:
            if needsCSRF, allowCSRFRefresh {
                csrfToken = nil
                return try await attemptOnce(
                    method, path, query: query, body: body, contentType: contentType,
                    authenticated: authenticated, allowCSRFRefresh: false
                )
            }
            throw APIError.forbidden(Self.message(from: data) ?? String(localized: "You don't have permission to do that."))
        case 404:
            throw APIError.notFound(Self.message(from: data) ?? String(localized: "Not found."))
        case 429:
            throw APIError.rateLimited
        default:
            throw APIError.server(
                status: http.statusCode,
                message: Self.message(from: data) ?? String(localized: "Something went wrong (\(http.statusCode)).")
            )
        }
    }

    private func fetchCSRF() async -> String? {
        if let csrfToken { return csrfToken }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/csrf"))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let value = json["token"].text else { return nil }
        csrfToken = value
        return value
    }

    // MARK: - Decoding

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = DateParsing.parse(raw) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(raw)")
            }
            return date
        }
        return decoder
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try makeDecoder().decode(type, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    private static func message(from data: Data) -> String? {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        return json["error"].text ?? json["message"].text
    }

    private static func isTransient(_ error: APIError) -> Bool {
        switch error {
        case .transport, .rateLimited: return true
        case .server(let status, _): return [502, 503, 504].contains(status)
        default: return false
        }
    }
}
