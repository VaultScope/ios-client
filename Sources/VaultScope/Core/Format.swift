import Foundation

/// A monetary amount. The API sends decimal strings (`"5.99"`); numbers are accepted too.
struct Money: Decodable, Sendable, Hashable {
    var value: Decimal

    init(_ value: Decimal) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self.value = Decimal(string: string, locale: Locale(identifier: "en_US_POSIX")) ?? 0
        } else if let double = try? container.decode(Double.self) {
            self.value = Decimal(string: String(double), locale: Locale(identifier: "en_US_POSIX")) ?? 0
        } else {
            self.value = 0
        }
    }

    var formatted: String {
        value.formatted(.currency(code: "EUR").locale(Locale.current))
    }
}

enum DateParsing {
    /// Parses the API's timestamps (`2026-12-16T09:00:00.123456Z`) and plain dates (`2026-12-16`).
    static func parse(_ raw: String) -> Date? {
        var text = raw
        // Drop fractional seconds; sub-second precision is irrelevant here.
        if let dot = text.firstIndex(of: ".") {
            let afterDot = text[text.index(after: dot)...]
            let digitCount = afterDot.prefix(while: { $0.isNumber }).count
            let rest = afterDot.dropFirst(digitCount)
            text = String(text[..<dot]) + String(rest)
        }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        if let date = full.date(from: text) { return date }

        let dateOnly = ISO8601DateFormatter()
        dateOnly.formatOptions = [.withFullDate]
        return dateOnly.date(from: text)
    }
}

extension Date {
    var shortDate: String {
        formatted(date: .abbreviated, time: .omitted)
    }

    var shortDateTime: String {
        formatted(date: .abbreviated, time: .shortened)
    }

    var relative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

extension String {
    /// Title-cases a snake_case or kebab-case API value for display: `waiting_customer` → "Waiting Customer".
    var humanized: String {
        replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A localized label for a status, category or action value from the API.
    /// Values the app doesn't know yet fall back to `humanized`.
    var displayText: String {
        switch lowercased() {
        // Service, server and node states
        case "running": return String(localized: "Running", comment: "Status")
        case "active": return String(localized: "Active", comment: "Status")
        case "pending": return String(localized: "Pending", comment: "Status")
        case "suspended": return String(localized: "Suspended", comment: "Status")
        case "terminated": return String(localized: "Terminated", comment: "Status")
        case "stopped": return String(localized: "Stopped", comment: "Status")
        case "offline": return String(localized: "Offline", comment: "Status")
        case "online": return String(localized: "Online", comment: "Status")
        case "starting": return String(localized: "Starting", comment: "Status")
        case "stopping": return String(localized: "Stopping", comment: "Status")
        case "provisioning": return String(localized: "Provisioning", comment: "Status")
        case "installing": return String(localized: "Installing", comment: "Status")
        case "connected": return String(localized: "Connected", comment: "Status")
        case "verified": return String(localized: "Verified", comment: "Status")
        case "unverified": return String(localized: "Unverified", comment: "Status")
        case "ready": return String(localized: "Ready", comment: "Status")
        case "failed": return String(localized: "Failed", comment: "Status")
        case "error": return String(localized: "Error", comment: "Status")
        case "unreachable": return String(localized: "Unreachable", comment: "Status")
        case "unknown": return String(localized: "Unknown", comment: "Status")
        // Order states
        case "payment_received": return String(localized: "Payment Received", comment: "Order state")
        case "hardware_setup": return String(localized: "Hardware Setup", comment: "Order state")
        case "action_required": return String(localized: "Action Required", comment: "Order state")
        case "cancelled": return String(localized: "Cancelled", comment: "Status")
        // Invoices
        case "draft": return String(localized: "Draft", comment: "Invoice status")
        case "paid": return String(localized: "Paid", comment: "Invoice status")
        case "overdue": return String(localized: "Overdue", comment: "Invoice status")
        case "void": return String(localized: "Void", comment: "Invoice status")
        case "refunded": return String(localized: "Refunded", comment: "Invoice status")
        case "kleinunternehmer_19_ustg": return String(localized: "Small business, no VAT (§ 19 UStG)", comment: "Tax regime")
        case "standard_vat_19": return String(localized: "19% VAT", comment: "Tax regime")
        case "unverified_pending": return String(localized: "Tax status pending", comment: "Tax regime")
        // Tickets
        case "open": return String(localized: "Open", comment: "Ticket status")
        case "in_progress": return String(localized: "In Progress", comment: "Ticket status")
        case "waiting_customer": return String(localized: "Awaiting Your Reply", comment: "Ticket status")
        case "closed": return String(localized: "Closed", comment: "Ticket status")
        case "low": return String(localized: "Low", comment: "Ticket priority")
        case "normal": return String(localized: "Normal", comment: "Ticket priority")
        case "high": return String(localized: "High", comment: "Ticket priority")
        case "critical": return String(localized: "Critical", comment: "Ticket priority")
        // Ports of game servers
        case "game": return String(localized: "Game", comment: "Port role")
        case "query": return String(localized: "Query", comment: "Port role")
        case "rcon": return "RCON"
        case "voice": return String(localized: "Voice", comment: "Port role")
        case "extra": return String(localized: "Additional Port", comment: "Port role")
        // Activity categories
        case "account": return String(localized: "Account", comment: "Activity category")
        case "auth": return String(localized: "Sign-in", comment: "Activity category")
        case "billing": return String(localized: "Billing", comment: "Activity category")
        case "security": return String(localized: "Security", comment: "Activity category")
        case "service", "services": return String(localized: "Services", comment: "Activity category")
        case "ocd": return String(localized: "Apps", comment: "Activity category")
        case "infrastructure": return String(localized: "Infrastructure", comment: "Activity category")
        case "customer": return String(localized: "Customer", comment: "Activity category")
        // Activity actions
        case "login": return String(localized: "Signed in", comment: "Activity")
        case "registered": return String(localized: "Account created", comment: "Activity")
        case "password_reset": return String(localized: "Password reset", comment: "Activity")
        case "profile_updated": return String(localized: "Profile updated", comment: "Activity")
        case "2fa_enabled": return String(localized: "Two-factor authentication turned on", comment: "Activity")
        case "2fa_disabled": return String(localized: "Two-factor authentication turned off", comment: "Activity")
        case "2fa_recovery_used": return String(localized: "Recovery code used", comment: "Activity")
        case "security.passkey_added": return String(localized: "Passkey added", comment: "Activity")
        case "security.passkey_removed": return String(localized: "Passkey removed", comment: "Activity")
        case "security.passkey_failed": return String(localized: "Passkey sign-in failed", comment: "Activity")
        case "security.sftp_password": return String(localized: "File access password changed", comment: "Activity")
        case "security.sftp_password_failed": return String(localized: "File access password change failed", comment: "Activity")
        case "api_key_created": return String(localized: "API key created", comment: "Activity")
        case "api_key_revoked": return String(localized: "API key revoked", comment: "Activity")
        case "discord_unlinked": return String(localized: "Discord unlinked", comment: "Activity")
        case "account.data_export": return String(localized: "Data export requested", comment: "Activity")
        case "account_closed": return String(localized: "Account closed", comment: "Activity")
        case "invoice_paid": return String(localized: "Invoice paid", comment: "Activity")
        case "invoice_overdue": return String(localized: "Invoice overdue", comment: "Activity")
        case "service_renamed": return String(localized: "Service renamed", comment: "Activity")
        case "service.order_state_updated": return String(localized: "Order status updated", comment: "Activity")
        case "reactivated": return String(localized: "Reactivated", comment: "Activity")
        case "app_version_update": return String(localized: "App updated", comment: "Activity")
        case "ocd_bundle_exported": return String(localized: "Export bundle created", comment: "Activity")
        case "created": return String(localized: "Created", comment: "Activity")
        case "updated": return String(localized: "Updated", comment: "Activity")
        case "removed": return String(localized: "Removed", comment: "Activity")
        default: return humanized
        }
    }
}

extension Int {
    /// Memory sizes given in MB, shown as "4 GB" or "512 MB".
    var megabytesText: String {
        self >= 1024 && self % 1024 == 0 ? "\(self / 1024) GB" : "\(self) MB"
    }
}

/// Links to vaultscope.de, on the German site when the app runs in German.
enum Website {
    static func url(_ path: String = "") -> URL {
        let german = Bundle.main.preferredLocalizations.first == "de"
        return URL(string: "https://vaultscope.de" + (german ? "/de" : "") + path)!
    }
}
