import Foundation

private let store = "/api/storefront"

enum LoginOutcome: Sendable {
    case signedIn(token: String, name: String?)
    case needsCode
}

enum PowerAction: String, Sendable, CaseIterable {
    case start, stop, restart, kill

    var title: String {
        switch self {
        case .start: return String(localized: "Start")
        case .stop: return String(localized: "Stop")
        case .restart: return String(localized: "Restart")
        case .kill: return String(localized: "Force Stop")
        }
    }

    var symbol: String {
        switch self {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .restart: return "arrow.clockwise"
        case .kill: return "bolt.slash.fill"
        }
    }

    var progressMessage: String {
        switch self {
        case .start: return String(localized: "Starting…")
        case .stop: return String(localized: "Stopping…")
        case .restart: return String(localized: "Restarting…")
        case .kill: return String(localized: "Stopping…")
        }
    }
}

// MARK: - Authentication

extension APIClient {
    func login(identifier: String, password: String, code: String?) async throws -> LoginOutcome {
        var body: [String: JSONValue] = [
            "password": .string(password),
            "audience": "storefront",
        ]
        if identifier.contains("@") {
            body["email"] = .string(identifier)
        } else {
            body["email"] = ""
            body["username"] = .string(identifier)
        }
        if let code, !code.isEmpty { body["totp_code"] = .string(code) }

        let json: JSONValue = try await request(.post, "/api/auth/login", body: .object(body), authenticated: false)
        if json["mfa_required"].bool == true { return .needsCode }
        guard let token = json["token"].text else {
            throw APIError.decoding("Missing token in sign-in response")
        }
        return .signedIn(token: token, name: json["name"].text ?? json["username"].text)
    }

    func logout() async {
        try? await perform(.post, "/api/auth/logout")
    }

    func forgotPassword(email: String) async throws {
        try await perform(.post, "/api/auth/forgot-password", body: ["email": .string(email)], authenticated: false)
    }

    func sseTicket() async throws -> String {
        let json: JSONValue = try await request(.post, "/api/auth/sse-ticket")
        guard let ticket = json["ticket"].text else { throw APIError.decoding("Missing ticket") }
        return ticket
    }
}

// MARK: - Profile & account

extension APIClient {
    func profile() async throws -> Profile {
        try await request(.get, "\(store)/profile")
    }

    func updateProfile(_ fields: [String: JSONValue]) async throws -> Profile {
        try await request(.put, "\(store)/profile", body: .object(fields))
    }

    func changePassword(current: String, new: String) async throws {
        try await perform(.post, "\(store)/profile/password", body: [
            "current_password": .string(current),
            "new_password": .string(new),
        ])
    }

    func verifyVAT(_ vatID: String) async throws -> VATCheck {
        try await request(.post, "\(store)/profile/verify-vat", body: ["vat_id": .string(vatID)])
    }

    func billingEmails() async throws -> [BillingEmail] {
        try await request(.get, "\(store)/profile/billing-emails")
    }

    func addBillingEmail(_ email: String) async throws {
        try await perform(.post, "\(store)/profile/billing-emails", body: ["email": .string(email)])
    }

    func deleteBillingEmail(id: String) async throws {
        try await perform(.delete, "\(store)/profile/billing-emails/\(id)")
    }

    func resendBillingEmail(id: String) async throws {
        try await perform(.post, "\(store)/profile/billing-emails/\(id)/resend")
    }

    func mfaSetup() async throws -> MFASetup {
        try await request(.post, "\(store)/profile/mfa/setup")
    }

    func mfaEnable(code: String) async throws -> MFAEnabled {
        try await request(.post, "\(store)/profile/mfa/enable", body: ["code": .string(code)])
    }

    func mfaDisable(code: String?, password: String?) async throws {
        try await perform(.post, "\(store)/profile/mfa/disable", body: [
            "code": .optional(code),
            "password": .optional(password),
        ])
    }

    func requestDataExport() async throws {
        try await perform(.post, "\(store)/profile/data-export")
    }

    func deleteAccount(password: String?) async throws {
        try await perform(.delete, "\(store)/profile", body: ["password": .optional(password)])
    }

    func resetSftpPassword(currentPassword: String) async throws -> SftpPasswordReset {
        try await request(.post, "\(store)/profile/sftp-password", body: ["current_password": .string(currentPassword)])
    }

    func passkeys() async throws -> [Passkey] {
        try await request(.get, "\(store)/profile/passkeys")
    }

    func deletePasskey(id: String) async throws {
        try await perform(.delete, "\(store)/profile/passkeys/\(id)")
    }

    func discordStatus() async throws -> DiscordStatus {
        try await request(.get, "\(store)/discord")
    }

    func unlinkDiscord() async throws {
        try await perform(.delete, "\(store)/discord")
    }

    func apiKeys() async throws -> [APIKey] {
        try await request(.get, "\(store)/api-keys")
    }

    func createAPIKey(name: String, expiresInDays: Int?, scopes: [String], channels: [String]) async throws -> APIKey {
        var body: [String: JSONValue] = [
            "name": .string(name),
            "scopes": .array(scopes.map(JSONValue.string)),
            "channels": .array(channels.map(JSONValue.string)),
        ]
        if let expiresInDays { body["expires_in_days"] = .number(Double(expiresInDays)) }
        return try await request(.post, "\(store)/api-keys", body: .object(body))
    }

    func revokeAPIKey(id: String) async throws {
        try await perform(.delete, "\(store)/api-keys/\(id)")
    }

    func activity(page: Int, perPage: Int = 25, search: String? = nil) async throws -> ActivityPage {
        var query = ["page": String(page), "per_page": String(perPage), "paginate": "true"]
        if let search, !search.trimmed.isEmpty { query["search"] = search.trimmed }
        return try await request(.get, "\(store)/activity", query: query)
    }

    func recentActivity(limit: Int) async throws -> [ActivityEntry] {
        try await request(.get, "\(store)/activity", query: ["limit": String(limit)])
    }
}

// MARK: - Billing

extension APIClient {
    func billing() async throws -> BillingSummary {
        try await request(.get, "\(store)/billing")
    }

    func invoices() async throws -> [Invoice] {
        try await request(.get, "\(store)/invoices")
    }

    func invoicePDF(id: String) async throws -> Data {
        try await send(.get, "\(store)/invoices/\(id)/pdf")
    }
}

// MARK: - Services

extension APIClient {
    func catalog() async throws -> [Product] {
        try await request(.get, "\(store)/catalog", authenticated: false)
    }

    func services() async throws -> [Service] {
        try await request(.get, "\(store)/services")
    }

    func service(id: String) async throws -> Service {
        try await request(.get, "\(store)/services/\(id)")
    }

    func ports(serviceID: String) async throws -> [ServicePort] {
        try await request(.get, "\(store)/services/\(serviceID)/ports")
    }

    func credentials(serviceID: String) async throws -> ServiceCredentials {
        try await request(.get, "\(store)/services/\(serviceID)/credentials")
    }

    func power(serviceID: String, action: PowerAction) async throws {
        try await perform(.post, "\(store)/services/\(serviceID)/\(action.rawValue)")
    }

    func reinstall(serviceID: String, os: String) async throws {
        try await perform(.post, "\(store)/services/\(serviceID)/reinstall", body: ["os": .string(os)])
    }

    func rename(serviceID: String, name: String) async throws {
        try await perform(.patch, "\(store)/services/\(serviceID)", body: ["name": .string(name)])
    }

    func cancel(serviceID: String, immediately: Bool, reason: String?) async throws {
        try await perform(.post, "\(store)/services/\(serviceID)/cancel", body: [
            "mode": immediately ? "immediate" : "period_end",
            "reason": .optional(reason),
        ])
    }

    func uncancel(serviceID: String) async throws {
        try await perform(.post, "\(store)/services/\(serviceID)/uncancel")
    }

    func delete(serviceID: String) async throws {
        try await perform(.delete, "\(store)/services/\(serviceID)")
    }

    /// Out-of-band (IPMI/KVM) session details for a dedicated server.
    func ipmiSession(serviceID: String) async throws -> JSONValue {
        try await request(.post, "\(store)/services/\(serviceID)/ipmi", body: [:])
    }

    /// Browser console session for a VPS or container.
    func consoleSession(serviceID: String) async throws -> JSONValue {
        try await request(.post, "\(store)/services/\(serviceID)/console")
    }
}

// MARK: - OCD

extension APIClient {
    func ocdRuntime(serviceID: String) async throws -> OcdRuntime {
        let json: JSONValue = try await request(.get, "\(store)/ocd/instances/\(serviceID)/pelican")
        return OcdRuntime(json: json)
    }

    func ocdLogs(serviceID: String) async throws -> OcdLogs {
        let json: JSONValue = try await request(.get, "\(store)/ocd/instances/\(serviceID)/logs")
        return OcdLogs(json: json)
    }

    func ocdVersion(serviceID: String) async throws -> InstanceVersion {
        let json: JSONValue = try await request(.get, "\(store)/ocd/instances/\(serviceID)/version")
        return InstanceVersion(json: json)
    }

    func ocdUpdate(serviceID: String) async throws {
        try await perform(.post, "\(store)/ocd/instances/\(serviceID)/update", body: ["accept_risks": true])
    }

    func ocdReinstall(serviceID: String) async throws {
        try await perform(.post, "\(store)/ocd/instances/\(serviceID)/reinstall")
    }

    func ocdUpdateEnvironment(serviceID: String, env: [String: String], templateSlug: String?, composeYAML: String?) async throws {
        var body: [String: JSONValue] = [
            "env": .object(env.mapValues(JSONValue.string)),
            "ocd_template_slug": .optional(templateSlug),
        ]
        if let composeYAML, !composeYAML.trimmed.isEmpty { body["custom_compose_yaml"] = .string(composeYAML) }
        try await perform(.put, "\(store)/ocd/instances/\(serviceID)/env", body: .object(body))
    }

    func ocdAssignGroup(serviceID: String, groupID: String?) async throws {
        try await perform(.post, "\(store)/ocd/instances/\(serviceID)/assign-group", body: ["group_id": .optional(groupID)])
    }

    func ocdDatabases(serviceID: String) async throws -> OcdDatabases {
        let json: JSONValue = try await request(.get, "\(store)/ocd/instances/\(serviceID)/databases")
        return OcdDatabases(json: json)
    }

    func ocdCreateDatabase(serviceID: String, name: String, remote: String, hostID: Int?) async throws {
        var body: [String: JSONValue] = ["database": .string(name), "remote": .string(remote)]
        if let hostID { body["host"] = .number(Double(hostID)) }
        try await perform(.post, "\(store)/ocd/instances/\(serviceID)/databases", body: .object(body))
    }

    func ocdResetDatabasePassword(serviceID: String, databaseID: String) async throws -> JSONValue {
        try await request(.post, "\(store)/ocd/instances/\(serviceID)/databases/\(databaseID)/reset-password")
    }

    func ocdDeleteDatabase(serviceID: String, databaseID: String) async throws {
        try await perform(.delete, "\(store)/ocd/instances/\(serviceID)/databases/\(databaseID)")
    }

    func ocdDomains(serviceID: String?) async throws -> OcdDomainsOverview {
        let query = serviceID.map { ["service_id": $0] } ?? [:]
        let json: JSONValue = try await request(.get, "\(store)/ocd/domains", query: query)
        return OcdDomainsOverview(json: json)
    }

    func ocdCreateDomain(serviceID: String, domain: String, custom: Bool, targetPort: Int?) async throws {
        var body: [String: JSONValue] = [
            "service_id": .string(serviceID),
            "domain_type": custom ? "custom_domain" : "vaultscope_subdomain",
            "domain": .string(domain),
        ]
        if let targetPort { body["target_port"] = .number(Double(targetPort)) }
        try await perform(.post, "\(store)/ocd/domains", body: .object(body))
    }

    func ocdVerifyDomain(id: String) async throws -> JSONValue {
        try await request(.post, "\(store)/ocd/domains/\(id)/verify", body: ["set_as_primary_hostname": false])
    }

    func ocdSetPrimaryDomain(id: String) async throws {
        try await perform(.post, "\(store)/ocd/domains/\(id)/primary", body: [:])
    }

    func ocdDeleteDomain(id: String) async throws {
        try await perform(.delete, "\(store)/ocd/domains/\(id)")
    }

    func ocdGroups() async throws -> [OcdGroup] {
        let json: JSONValue = try await request(.get, "\(store)/ocd/groups")
        return json.array.compactMap(OcdGroup.init(json:))
    }

    func ocdCreateGroup(name: String, description: String, nodeID: String?) async throws {
        try await perform(.post, "\(store)/ocd/groups", body: [
            "name": .string(name),
            "description": .string(description),
            "target_node_id": .optional(nodeID),
        ])
    }

    func ocdUpdateGroup(id: String, name: String, description: String) async throws {
        try await perform(.put, "\(store)/ocd/groups/\(id)", body: [
            "name": .string(name),
            "description": .string(description),
        ])
    }

    func ocdDeleteGroup(id: String) async throws {
        try await perform(.delete, "\(store)/ocd/groups/\(id)")
    }

    func ocdGroupAction(id: String, action: PowerAction) async throws {
        try await perform(.post, "\(store)/ocd/groups/\(id)/action", body: ["action": .string(action.rawValue)])
    }

    func ocdNodes() async throws -> [OcdNode] {
        let json: JSONValue = try await request(.get, "\(store)/ocd/nodes")
        return json["connected_nodes"].array.compactMap(OcdNode.init(json:))
    }

    func ocdCreateNode(name: String, host: String, port: Int, user: String, privateKey: String) async throws {
        try await perform(.post, "\(store)/ocd/nodes", body: [
            "name": .string(name),
            "node_type": "external_vps",
            "host_ip": .string(host),
            "ssh_port": .number(Double(port)),
            "ssh_user": .string(user),
            "ssh_private_key": .string(privateKey),
        ])
    }

    func ocdVerifyNode(id: String) async throws {
        try await perform(.post, "\(store)/ocd/nodes/\(id)/verify")
    }

    func ocdDeleteNode(id: String) async throws {
        try await perform(.delete, "\(store)/ocd/nodes/\(id)")
    }

    /// The compose definition currently used for one app.
    func ocdExport(serviceID: String) async throws -> JSONValue {
        try await request(.get, "\(store)/ocd/export", query: ["scope": "app", "service_id": serviceID])
    }

    /// Generates a portable bundle (compose file, environment, restore script) for one app.
    func ocdPortableBundle(serviceID: String) async throws -> JSONValue {
        let json: JSONValue = try await request(.post, "\(store)/ocd/migrate", body: [
            "scope": "app",
            "service_ids": [.string(serviceID)],
            "destination_type": "export_bundle",
            "include_volumes": true,
        ])
        return json["portable_bundle"]
    }
}

// MARK: - Support

extension APIClient {
    func tickets() async throws -> [Ticket] {
        try await request(.get, "\(store)/tickets")
    }

    func ticket(id: String) async throws -> TicketDetail {
        try await request(.get, "\(store)/tickets/\(id)")
    }

    func createTicket(
        subject: String,
        content: String,
        category: String,
        priority: String,
        serviceID: String?,
        attachments: [UploadedAttachment]
    ) async throws -> Ticket {
        var body: [String: JSONValue] = [
            "subject": .string(subject),
            "content": .string(content),
            "category": .string(category),
            "priority": .string(priority),
            "related_service_id": .optional(serviceID),
        ]
        if !attachments.isEmpty { body["attachments"] = .array(attachments.map(\.asJSON)) }
        return try await request(.post, "\(store)/tickets", body: .object(body))
    }

    func reply(ticketID: String, content: String, attachments: [UploadedAttachment]) async throws -> TicketMessage {
        var body: [String: JSONValue] = ["content": .string(content)]
        if !attachments.isEmpty { body["attachments"] = .array(attachments.map(\.asJSON)) }
        return try await request(.post, "\(store)/tickets/\(ticketID)/messages", body: .object(body))
    }

    func uploadAttachment(ticketID: String, fileName: String, mimeType: String, data: Data) async throws -> UploadedAttachment {
        let response = try await upload(
            path: "\(store)/tickets/\(ticketID)/attachments",
            fileName: fileName, mimeType: mimeType, data: data
        )
        return try Self.decode(UploadedAttachment.self, from: response)
    }

    /// Downloads an attachment. The API serves them behind authentication.
    func attachmentData(url: String) async throws -> Data {
        var path = url
        if let parsed = URL(string: url), parsed.host != nil { path = parsed.path }
        if !path.hasPrefix("/") { path = "/" + path }
        // Ticket uploads are only served behind authentication, under /api.
        if path.hasPrefix("/uploads/tickets/") { path = "/api" + path }
        return try await send(.get, path)
    }
}
