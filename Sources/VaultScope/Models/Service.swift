import Foundation

/// What kind of product a service is. Mirrors the web dashboard's `classifyService`.
enum ServiceKind: String, CaseIterable, Identifiable, Sendable {
    case vps, dedicated, ocd, game, storage, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vps: return String(localized: "Cloud VPS")
        case .dedicated: return String(localized: "Dedicated Server")
        case .ocd: return String(localized: "App")
        case .game: return String(localized: "Game Server")
        case .storage: return String(localized: "SFTP Storage")
        case .other: return String(localized: "Other")
        }
    }

    var pluralTitle: String {
        switch self {
        case .vps: return String(localized: "Cloud VPS")
        case .dedicated: return String(localized: "Dedicated Servers")
        case .ocd: return String(localized: "Apps")
        case .game: return String(localized: "Game Servers")
        case .storage: return String(localized: "SFTP Storage")
        case .other: return String(localized: "Other")
        }
    }

    var symbol: String {
        switch self {
        case .vps: return "server.rack"
        case .dedicated: return "externaldrive"
        case .ocd: return "shippingbox"
        case .game: return "gamecontroller"
        case .storage: return "folder"
        case .other: return "square.stack.3d.up"
        }
    }

    /// Runs on the OCD engine (Pelican), so it has container controls.
    var isContainer: Bool { self == .ocd || self == .game }
}

struct Service: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var name: String
    var status: String
    var providerResourceId: String
    var ip: String
    var hostname: String
    var config: JSONValue
    var price: Money
    var nextDue: Date?
    var createdAt: Date?
    var cancelAtPeriodEnd: Bool
    var cancellationReason: String?
    var isTrial: Bool
    var trialEndsAt: Date?
    var quotaGb: Int?
    var orderState: String
    var orderStateNote: String?
    var ocdGroupId: String?
    var ocdTemplateSlug: String?
    var productId: String
    var productCategory: String?
    var productProvider: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status, ip, hostname, config, price
        case providerResourceId = "provider_resource_id"
        case nextDue = "next_due"
        case createdAt = "created_at"
        case cancelAtPeriodEnd = "cancel_at_period_end"
        case cancellationReason = "cancellation_reason"
        case isTrial = "is_trial"
        case trialEndsAt = "trial_ends_at"
        case quotaGb = "quota_gb"
        case orderState = "order_state"
        case orderStateNote = "order_state_note"
        case ocdGroupId = "ocd_group_id"
        case ocdTemplateSlug = "ocd_template_slug"
        case productId = "product_id"
        case productCategory = "product_category"
        case productProvider = "product_provider"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.text(.name)
        status = c.text(.status, "pending")
        providerResourceId = c.text(.providerResourceId)
        ip = c.text(.ip)
        hostname = c.text(.hostname)
        config = c.json(.config)
        price = c.amount(.price)
        nextDue = c.timestamp(.nextDue)
        createdAt = c.timestamp(.createdAt)
        cancelAtPeriodEnd = c.flag(.cancelAtPeriodEnd)
        cancellationReason = c.optionalText(.cancellationReason)
        isTrial = c.flag(.isTrial)
        trialEndsAt = c.timestamp(.trialEndsAt)
        quotaGb = c.number(.quotaGb)
        orderState = c.text(.orderState, "active")
        orderStateNote = c.optionalText(.orderStateNote)
        ocdGroupId = c.optionalText(.ocdGroupId)
        ocdTemplateSlug = c.optionalText(.ocdTemplateSlug)
        productId = c.text(.productId)
        productCategory = c.optionalText(.productCategory)
        productProvider = c.optionalText(.productProvider)
    }

    // MARK: Derived

    var kind: ServiceKind {
        let category = (productCategory ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        let provider = (productProvider ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        if ["sftp", "storage"].contains(category) || provider == "sftpgo" { return .storage }
        if ["ds", "dedicated", "dedicated servers", "bare-metal"].contains(category)
            || ["reliablesite", "vaultscope_dedicated"].contains(provider) { return .dedicated }
        if ["gameserver", "game", "games"].contains(category) { return .game }
        if ["odp", "ocd"].contains(category) || ["pelican", "ocd_engine"].contains(provider) { return .ocd }
        if ["vps", "cloud"].contains(category) || provider == "hetzner_cloud" { return .vps }
        if category.isEmpty, provider.isEmpty, !config["storage_gb"].isNull { return .storage }
        return .other
    }

    var isRunning: Bool { status == "running" || status == "active" }
    var isTerminated: Bool { status == "terminated" }

    /// Name for lists: the customer's chosen name, then the hostname, then a short id.
    var displayName: String {
        if !name.trimmed.isEmpty { return name }
        if !hostname.isEmpty { return hostname }
        return String(localized: "Service \(String(id.prefix(8)))")
    }

    var statusTitle: String {
        if cancelAtPeriodEnd, !isTerminated { return String(localized: "Cancelling", comment: "Status of a service that ends at the end of the billing period") }
        return status.displayText
    }

    /// Environment variables of an OCD app, sorted for stable display.
    var environment: [(key: String, value: String)] {
        config["env"].object
            .map { (key: $0.key, value: $0.value.text ?? "") }
            .sorted { $0.key < $1.key }
    }

    var customComposeYAML: String? {
        config["custom_compose_yaml"].text
    }
}

/// A catalog product. Used only to describe a service's plan (name and specs).
struct Product: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var name: String
    var category: String
    var provider: String
    var specs: JSONValue
    var price: Money
    var billingCycle: String

    enum CodingKeys: String, CodingKey {
        case id, name, category, provider, specs, price
        case billingCycle = "billing_cycle"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.text(.name)
        category = c.text(.category)
        provider = c.text(.provider)
        specs = c.json(.specs)
        price = c.amount(.price)
        billingCycle = c.text(.billingCycle)
    }

    /// Human-readable spec lines (CPU, memory, storage, location) for a plan.
    var specRows: [DetailRow] {
        var rows: [DetailRow] = []
        let cpu = specs["cpu"].text ?? specs["server_type"].text
            ?? specs["cpu_cores"].int.map { "\($0) vCPU" }
            ?? specs["cores"].int.map { "\($0) vCPU" }
        if let cpu { rows.append(DetailRow(String(localized: "Processor"), cpu)) }

        let ram = specs["ram"].text
            ?? specs["ram_mb"].int.map(\.megabytesText)
            ?? specs["memory_gb"].int.map { "\($0) GB" }
        if let ram { rows.append(DetailRow(String(localized: "Memory"), ram)) }

        let disk = specs["disk"].text
            ?? specs["disk_gb"].int.map { "\($0) GB" }
            ?? specs["storage_gb"].int.map { "\($0) GB" }
        if let disk { rows.append(DetailRow(String(localized: "Storage"), disk)) }

        if let location = specs["location"].text { rows.append(DetailRow(String(localized: "Location"), location)) }
        if let os = specs["os"].text { rows.append(DetailRow(String(localized: "Operating System"), os)) }
        return rows
    }
}

/// A labelled value shown in a details list.
struct DetailRow: Identifiable, Hashable, Sendable {
    let label: String
    let value: String
    var id: String { label }
    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

struct ServicePort: Identifiable, Decodable, Sendable, Hashable {
    var ip: String
    var port: Int
    var role: String
    var isPrimary: Bool
    var id: String { "\(ip):\(port):\(role)" }

    enum CodingKeys: String, CodingKey {
        case ip, port, role
        case isPrimary = "is_primary"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ip = c.text(.ip)
        port = c.number(.port) ?? 0
        role = c.text(.role, "extra")
        isPrimary = c.flag(.isPrimary)
    }
}

struct ServiceCredentials: Decodable, Sendable {
    var username: String
    var password: String?

    enum CodingKeys: String, CodingKey { case username, password }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = c.text(.username)
        password = c.optionalText(.password)
    }
}
