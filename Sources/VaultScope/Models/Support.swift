import Foundation

struct Ticket: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var number: String
    var category: String
    var subject: String
    var status: String
    var priority: String
    var relatedServiceId: String?
    var createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, category, subject, status, priority
        case number = "ticket_number"
        case relatedServiceId = "related_service_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        number = c.text(.number)
        category = c.text(.category, "support")
        subject = c.text(.subject)
        status = c.text(.status, "open")
        priority = c.text(.priority, "normal")
        relatedServiceId = c.optionalText(.relatedServiceId)
        createdAt = c.timestamp(.createdAt)
        updatedAt = c.timestamp(.updatedAt)
    }

    var isClosed: Bool { status == "closed" }
    var awaitsCustomer: Bool { status == "waiting_customer" }

    var statusTitle: String {
        switch status {
        case "open": return "Open"
        case "in_progress": return "In Progress"
        case "waiting_customer": return "Awaiting Your Reply"
        case "closed": return "Closed"
        default: return status.humanized
        }
    }
}

struct TicketAttachment: Identifiable, Hashable, Sendable {
    var url: String
    var filename: String
    var contentType: String
    var id: String { url }

    var isImage: Bool { contentType.lowercased().hasPrefix("image/") }
}

struct TicketMessage: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var ticketId: String
    var authorType: String
    var content: String
    var attachments: [TicketAttachment]
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, content, attachments
        case ticketId = "ticket_id"
        case authorType = "author_type"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ticketId = c.text(.ticketId)
        authorType = c.text(.authorType, "staff")
        content = c.text(.content)
        createdAt = c.timestamp(.createdAt) ?? Date()
        attachments = c.json(.attachments).array.compactMap { item in
            guard let url = item["url"].text else { return nil }
            return TicketAttachment(
                url: url,
                filename: item["filename"].text ?? "Attachment",
                contentType: item["content_type"].text ?? ""
            )
        }
    }

    var isFromCustomer: Bool { authorType == "customer" }
}

struct TicketDetail: Decodable, Sendable {
    var ticket: Ticket
    var messages: [TicketMessage]
    var relatedService: Service?

    enum CodingKeys: String, CodingKey {
        case ticket, messages
        case relatedService = "related_service"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ticket = try c.decode(Ticket.self, forKey: .ticket)
        messages = c.list(TicketMessage.self, .messages)
        relatedService = (try? c.decodeIfPresent(Service.self, forKey: .relatedService)) ?? nil
    }
}

struct UploadedAttachment: Decodable, Sendable, Identifiable, Hashable {
    var url: String
    var filename: String
    var contentType: String

    var id: String { url }

    enum CodingKeys: String, CodingKey {
        case url, filename
        case contentType = "content_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.text(.url)
        filename = c.text(.filename, "image.png")
        contentType = c.text(.contentType, "image/png")
    }

    var asJSON: JSONValue {
        ["url": .string(url), "filename": .string(filename), "content_type": .string(contentType)]
    }
}
