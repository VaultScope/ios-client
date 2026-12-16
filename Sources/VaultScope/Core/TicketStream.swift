import Foundation
import UIKit

/// Live ticket replies over Server-Sent Events.
///
/// The stream authenticates with a single-use ticket from `POST /api/auth/sse-ticket`
/// (the JWT never appears in a URL) and reconnects with backoff until cancelled.
enum TicketStream {
    static func messages(ticketID: String) -> AsyncStream<TicketMessage> {
        AsyncStream { continuation in
            let task = Task {
                var backoff: Double = 1
                while !Task.isCancelled {
                    do {
                        try await connect(ticketID: ticketID) { message in
                            backoff = 1
                            continuation.yield(message)
                        }
                    } catch is CancellationError {
                        break
                    } catch {
                        // Fall through to reconnect.
                    }
                    if Task.isCancelled { break }
                    try? await Task.sleep(for: .seconds(backoff))
                    backoff = min(backoff * 2, 30)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func connect(ticketID: String, onMessage: (TicketMessage) -> Void) async throws {
        let ticket = try await APIClient.shared.sseTicket()
        guard var components = URLComponents(url: APIClient.shared.baseURL, resolvingAgainstBaseURL: false) else { return }
        components.path = "/api/storefront/tickets/\(ticketID)/events"
        components.queryItems = [URLQueryItem(name: "ticket", value: ticket)]
        guard let url = components.url else { return }

        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.timeoutInterval = 60 * 60

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60 * 60
        config.timeoutIntervalForResource = 60 * 60 * 24
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }

        // Each event carries its JSON on a single `data:` line.
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let message = try? APIClient.decode(TicketMessage.self, from: data) else { continue }
            onMessage(message)
        }
    }
}

enum ImagePreparation {
    /// Re-encodes a picked photo as a JPEG no larger than `maxDimension`, so HEIC and huge originals upload reliably.
    static func jpeg(from data: Data, maxDimension: CGFloat = 2048) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: 0.85)
    }
}
