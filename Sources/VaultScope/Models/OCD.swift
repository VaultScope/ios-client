import Foundation

// OCD (apps and game servers on the Pelican engine). Most of these endpoints return loose JSON,
// so each type is built from a `JSONValue` and tolerates missing fields.

struct OcdGroup: Identifiable, Sendable, Hashable {
    let id: String
    var name: String
    var description: String
    var targetType: String
    var targetNodeId: String?
    var targetNodeName: String?
    var serviceIds: [String]

    init?(json: JSONValue) {
        guard let id = json["id"].text else { return nil }
        self.id = id
        name = json["name"].text ?? String(localized: "Group")
        description = json["description"].text ?? ""
        targetType = json["target_type"].text ?? ""
        targetNodeId = json["target_node_id"].text
        targetNodeName = json["target_node_name"].text
        serviceIds = json["service_ids"].array.compactMap(\.text)
    }
}

struct OcdNode: Identifiable, Sendable, Hashable {
    let id: String
    var name: String
    var nodeType: String
    var hostIP: String
    var sshPort: Int
    var sshUser: String
    var status: String
    var dockerVersion: String?
    var lastCheckedAt: Date?

    init?(json: JSONValue) {
        guard let id = json["id"].text else { return nil }
        self.id = id
        name = json["name"].text ?? String(localized: "Node")
        nodeType = json["node_type"].text ?? ""
        hostIP = json["host_ip"].text ?? ""
        sshPort = json["ssh_port"].int ?? 22
        sshUser = json["ssh_user"].text ?? ""
        status = json["status"].text ?? "unknown"
        dockerVersion = json["docker_version"].text
        lastCheckedAt = json["last_checked_at"].text.flatMap(DateParsing.parse)
    }

    var isVerified: Bool { ["connected", "verified", "ready", "online", "active"].contains(status.lowercased()) }
}

struct OcdDomain: Identifiable, Sendable, Hashable {
    let id: String
    var domain: String
    var domainType: String
    var dnsVerified: Bool
    var isPrimary: Bool
    var routingTarget: String?
    var targetPort: Int?
    var verificationName: String?
    var verificationValue: String?
    var serviceId: String?

    init?(json: JSONValue) {
        guard let id = json["id"].text else { return nil }
        self.id = id
        domain = json["domain"].text ?? ""
        domainType = json["domain_type"].text ?? "vaultscope_subdomain"
        dnsVerified = json["dns_verified"].bool ?? false
        isPrimary = json["is_primary"].bool ?? json["primary"].bool ?? false
        routingTarget = json["routing_target"].text
        targetPort = json["target_port"].int
        verificationName = json["verification_record_name"].text
        verificationValue = json["verification_record_value"].text
        serviceId = json["service_id"].text
    }

    var isCustom: Bool { domainType == "custom_domain" }
}

struct OcdDomainsOverview: Sendable {
    var domains: [OcdDomain]
    var usedSubdomains: Int?
    var totalSubdomainLimit: Int?
    var remainingSubdomains: Int?
    var subdomainBase: String
    var addonActive: Bool

    init(json: JSONValue) {
        domains = json["domains"].array.compactMap(OcdDomain.init(json:))
        usedSubdomains = json["quota"]["used_subdomains"].int
        totalSubdomainLimit = json["quota"]["total_subdomain_limit"].int
        remainingSubdomains = json["quota"]["remaining_subdomains"].int
        subdomainBase = json["quota"]["subdomain_base"].text ?? "vaultscope.dev"
        addonActive = json["addon"]["active"].bool ?? false
    }
}

struct OcdDatabase: Identifiable, Sendable, Hashable {
    let id: String
    var database: String
    var username: String
    var host: String
    var remote: String

    init?(json: JSONValue) {
        guard let id = json["id"].text else { return nil }
        self.id = id
        database = json["database"].text ?? json["name"].text ?? ""
        username = json["username"].text ?? ""
        let hostValue = json["host"]
        if let address = hostValue["address"].text {
            host = hostValue["port"].text.map { "\(address):\($0)" } ?? address
        } else {
            host = hostValue.text ?? ""
        }
        remote = json["remote"].text ?? ""
    }
}

struct OcdDatabases: Sendable {
    var databases: [OcdDatabase]
    var hosts: [DatabaseHost]

    struct DatabaseHost: Identifiable, Sendable, Hashable {
        let id: Int
        var name: String
        var host: String
        var port: Int
    }

    init(json: JSONValue) {
        databases = json["databases"].array.compactMap(OcdDatabase.init(json:))
        hosts = json["hosts"].array.compactMap { item in
            guard let id = item["id"].int else { return nil }
            return DatabaseHost(
                id: id,
                name: item["name"].text ?? String(localized: "Host \(id)"),
                host: item["host"].text ?? "",
                port: item["port"].int ?? 3306
            )
        }
    }
}

struct EggVariable: Identifiable, Sendable, Hashable {
    var key: String
    var name: String
    var description: String
    var editable: Bool
    var isSecret: Bool
    var value: String
    var id: String { key }

    init?(json: JSONValue) {
        guard let key = json["env_variable"].text else { return nil }
        self.key = key
        name = json["name"].text ?? key
        description = json["description"].text ?? ""
        editable = json["editable"].bool ?? false
        isSecret = json["secret"].bool ?? false
        value = json["value"].text ?? ""
    }
}

/// Live container state from the panel.
struct OcdRuntime: Sendable {
    var state: String?
    var panelURL: URL?
    var isConfigured: Bool
    var isSuspended: Bool
    var panelStatus: String?
    var variables: [EggVariable]

    init(json: JSONValue) {
        let wings = json["wings_state"]
        state = (wings.text ?? wings["state"].text ?? wings["current_state"].text)?.lowercased()
        panelURL = json["panel_url"].text.flatMap(URL.init(string:))
        isConfigured = json["pelican_configured"].bool ?? false
        isSuspended = json["live_server"]["suspended"].bool ?? false
        panelStatus = json["live_server"]["status"].text
        variables = json["egg_variables"].array.compactMap(EggVariable.init(json:))
    }

    var isRunning: Bool { ["running", "active"].contains(state ?? "") }
    var isOffline: Bool { ["offline", "stopped"].contains(state ?? "") }

    var stateTitle: String {
        guard let state else { return String(localized: "Unknown", comment: "Status") }
        return state.displayText
    }
}

struct OcdLogs: Sendable {
    var text: String
    var source: String

    init(json: JSONValue) {
        text = json["logs"].text ?? ""
        source = json["source"].text ?? ""
    }

    var isLive: Bool { source == "pelican_wings" }
}

struct InstanceVersion: Sendable {
    var kind: String
    var deployed: String?
    var latest: String?
    var updateAvailable: Bool
    var note: String?

    init(json: JSONValue) {
        kind = json["kind"].text ?? "fixed"
        deployed = json["deployed"].text
        latest = json["latest"].text
        updateAvailable = json["update_available"].bool ?? false
        note = json["note"].text
    }
}
