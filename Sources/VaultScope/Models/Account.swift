import Foundation

struct Profile: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var username: String
    var name: String
    var email: String
    var phone: String
    var company: String
    var address: String
    var postalCode: String
    var city: String
    var country: String
    var vatId: String
    var vatVerified: Bool
    var twoFactorEnabled: Bool
    var emailVerified: Bool
    var createdAt: Date?
    var lastLogin: Date?

    enum CodingKeys: String, CodingKey {
        case id, username, name, email, phone, company, address, city, country
        case postalCode = "postal_code"
        case vatId = "vat_id"
        case vatVerified = "vat_verified"
        case twoFactorEnabled = "two_factor_enabled"
        case emailVerified = "email_verified"
        case createdAt = "created_at"
        case lastLogin = "last_login"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        username = c.text(.username)
        name = c.text(.name)
        email = c.text(.email)
        phone = c.text(.phone)
        company = c.text(.company)
        address = c.text(.address)
        postalCode = c.text(.postalCode)
        city = c.text(.city)
        country = c.text(.country)
        vatId = c.text(.vatId)
        vatVerified = c.flag(.vatVerified)
        twoFactorEnabled = c.flag(.twoFactorEnabled)
        emailVerified = c.flag(.emailVerified)
        createdAt = c.timestamp(.createdAt)
        lastLogin = c.timestamp(.lastLogin)
    }

    var displayName: String {
        if !name.trimmed.isEmpty { return name }
        if !username.isEmpty { return username }
        return email
    }
}

struct ActivityEntry: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var category: String
    var action: String
    var target: String
    var detail: String
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, category, action, target, detail
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id, UUID().uuidString)
        category = c.text(.category)
        action = c.text(.action)
        target = c.text(.target)
        detail = c.text(.detail)
        createdAt = c.timestamp(.createdAt)
    }
}

struct ActivityPage: Decodable, Sendable {
    var items: [ActivityEntry]
    var page: Int
    var totalPages: Int

    enum CodingKeys: String, CodingKey {
        case items, page
        case totalPages = "total_pages"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = c.list(ActivityEntry.self, .items)
        page = c.number(.page) ?? 1
        totalPages = c.number(.totalPages) ?? 1
    }
}

struct APIKey: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var name: String
    var keyPrefix: String
    var scopes: [String]
    var channels: [String]
    var lastUsedAt: Date?
    var expiresAt: Date?
    var createdAt: Date?
    /// Plaintext token. Only present in the response that creates the key.
    var token: String?

    enum CodingKeys: String, CodingKey {
        case id, name, scopes, channels, token
        case keyPrefix = "key_prefix"
        case lastUsedAt = "last_used_at"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.text(.name)
        keyPrefix = c.text(.keyPrefix)
        scopes = c.list(String.self, .scopes)
        channels = c.list(String.self, .channels)
        lastUsedAt = c.timestamp(.lastUsedAt)
        expiresAt = c.timestamp(.expiresAt)
        createdAt = c.timestamp(.createdAt)
        token = c.optionalText(.token)
    }
}

struct BillingEmail: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var email: String
    var verified: Bool

    enum CodingKeys: String, CodingKey { case id, email, verified }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        email = c.text(.email)
        verified = c.flag(.verified)
    }
}

struct Passkey: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var name: String
    var createdAt: Date?
    var lastUsedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.text(.name, String(localized: "Passkey"))
        createdAt = c.timestamp(.createdAt)
        lastUsedAt = c.timestamp(.lastUsedAt)
    }
}

struct MFASetup: Decodable, Sendable {
    var secret: String
    var url: String

    enum CodingKeys: String, CodingKey { case secret, url }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        secret = c.text(.secret)
        url = c.text(.url)
    }
}

struct MFAEnabled: Decodable, Sendable {
    var recoveryCodes: [String]

    enum CodingKeys: String, CodingKey { case recoveryCodes = "recovery_codes" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recoveryCodes = c.list(String.self, .recoveryCodes)
    }
}

struct DiscordStatus: Decodable, Sendable {
    var available: Bool
    var username: String?
    var linkedAt: Date?
    var lastError: String?

    enum CodingKeys: String, CodingKey { case available, link }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = c.flag(.available)
        let link = c.json(.link)
        username = link["discord_username"].text
        linkedAt = link["linked_at"].text.flatMap(DateParsing.parse)
        lastError = link["last_error"].text
    }

    var isLinked: Bool { username != nil }
}

struct VATCheck: Decodable, Sendable {
    var valid: Bool
    var companyName: String?
    var message: String

    enum CodingKeys: String, CodingKey {
        case valid, message
        case companyName = "company_name"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        valid = c.flag(.valid)
        companyName = c.optionalText(.companyName)
        message = c.text(.message)
    }
}

struct SftpPasswordReset: Decodable, Sendable {
    var username: String
    var password: String

    enum CodingKeys: String, CodingKey { case username, password }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = c.text(.username)
        password = c.text(.password)
    }
}
