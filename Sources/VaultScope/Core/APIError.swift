import Foundation

enum APIError: LocalizedError, Sendable {
    case offline
    case unauthorized
    case forbidden(String)
    case notFound(String)
    case rateLimited
    case server(status: Int, message: String)
    case decoding(String)
    case transport(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .offline:
            return "You're offline. Check your connection and try again."
        case .unauthorized:
            return "Your session has expired. Please sign in again."
        case .forbidden(let message):
            return message
        case .notFound(let message):
            return message
        case .rateLimited:
            return "Too many requests. Please wait a moment and try again."
        case .server(_, let message):
            return message
        case .decoding:
            return "VaultScope returned an unexpected response."
        case .transport(let message):
            return message
        case .invalid(let message):
            return message
        }
    }
}
