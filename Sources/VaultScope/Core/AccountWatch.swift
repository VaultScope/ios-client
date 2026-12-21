import BackgroundTasks
import Foundation
import UserNotifications

/// Notifications for account changes. VAMOS has no push channel for customers, so iOS wakes the app for a
/// background refresh now and then (iOS decides when; usually a few times an hour to a few times a day) and
/// the app compares what it finds with what it saw last time:
///
/// - support replied to a ticket, or closed it,
/// - a service became ready, was suspended or was terminated,
/// - a new invoice is due, or an invoice became overdue.
///
/// Nothing is posted for the state found on the first check, only for changes after it.
enum AccountWatch {
    static let taskIdentifier = "com.vaultscope.client.refresh"

    private static let enabledKey = "notificationsEnabled"
    private static let askedKey = "askedForNotifications"
    private static let snapshotKey = "accountWatchSnapshot"

    /// On unless turned off in App Settings.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Asks for permission once after the first sign-in. Later the user decides in Settings.
    static func requestAuthorizationIfNeeded() async {
        guard isEnabled, !UserDefaults.standard.bool(forKey: askedKey) else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asks iOS for the next background refresh. Called whenever the app goes to the background.
    static func schedule() {
        guard isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Stops refreshing and forgets what was seen, so another account starts fresh.
    static func reset() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        UserDefaults.standard.removeObject(forKey: snapshotKey)
    }

    // MARK: Check

    private struct Note {
        let key: String
        let title: String
        let body: String
        let link: DeepLink
    }

    /// Runs one check. Errors are dropped: the next refresh tries again.
    static func check() async {
        guard isEnabled else { return }
        // A background launch may not have started the UI, so the token can still be in the keychain only.
        if await !APIClient.shared.hasToken {
            guard let token = Keychain.read(AppModel.tokenAccount) else { return }
            await APIClient.shared.setToken(token)
        }
        guard let services = try? await APIClient.shared.services(),
              let tickets = try? await APIClient.shared.tickets() else { return }
        let invoices = (try? await APIClient.shared.invoices()) ?? []

        var now: [String: String] = [:]
        for service in services { now["s:\(service.id)"] = service.status }
        for ticket in tickets { now["t:\(ticket.id)"] = ticketState(ticket) }
        for invoice in invoices { now["i:\(invoice.id)"] = invoice.status }

        let before = UserDefaults.standard.dictionary(forKey: snapshotKey) as? [String: String]
        UserDefaults.standard.set(now, forKey: snapshotKey)
        guard let before else { return }

        var notes: [Note] = []
        for service in services {
            let old = before["s:\(service.id)"] ?? ""
            guard old != service.status else { continue }
            let name = service.displayName
            let link = DeepLink.service(service.id)
            if service.status == "suspended" {
                notes.append(Note(key: "s:\(service.id)", title: String(localized: "\(name) was suspended"), body: String(localized: "Open the service to see why."), link: link))
            } else if service.status == "terminated", !old.isEmpty {
                notes.append(Note(key: "s:\(service.id)", title: String(localized: "\(name) has ended"), body: String(localized: "The service was terminated."), link: link))
            } else if service.isRunning, old.isEmpty || ["pending", "provisioning", "installing", "suspended"].contains(old) {
                let body = old == "suspended" ? String(localized: "The service is active again.") : String(localized: "Your new service is up and running.")
                notes.append(Note(key: "s:\(service.id)", title: String(localized: "\(name) is ready"), body: body, link: link))
            }
        }
        for ticket in tickets {
            guard let old = before["t:\(ticket.id)"], old != ticketState(ticket) else { continue }
            let oldStatus = old.split(separator: "|").first.map(String.init) ?? ""
            if ticket.awaitsCustomer {
                notes.append(Note(key: "t:\(ticket.id)", title: String(localized: "Support replied"), body: ticket.subject, link: .ticket(ticket.id)))
            } else if ticket.isClosed, oldStatus != "closed" {
                notes.append(Note(key: "t:\(ticket.id)", title: String(localized: "Ticket closed"), body: ticket.subject, link: .ticket(ticket.id)))
            }
        }
        for invoice in invoices {
            let old = before["i:\(invoice.id)"] ?? ""
            guard old != invoice.status else { continue }
            if invoice.isOverdue {
                notes.append(Note(key: "i:\(invoice.id)", title: String(localized: "Invoice overdue"), body: "\(invoice.number) · \(invoice.total.formatted)", link: .billing))
            } else if old.isEmpty, invoice.isOpen {
                let due = invoice.dueDate.map { " · " + String(localized: "due \($0.shortDate)") } ?? ""
                notes.append(Note(key: "i:\(invoice.id)", title: String(localized: "New invoice"), body: "\(invoice.number) · \(invoice.total.formatted)\(due)", link: .billing))
            }
        }

        let center = UNUserNotificationCenter.current()
        for note in notes {
            let content = UNMutableNotificationContent()
            content.title = note.title
            content.body = note.body
            content.sound = .default
            content.threadIdentifier = String(note.key.prefix(1))
            content.userInfo = note.link.userInfo
            // Identified by item, so a newer change replaces the older notification about the same thing.
            try? await center.add(UNNotificationRequest(identifier: note.key, content: content, trigger: nil))
        }
    }

    private static func ticketState(_ ticket: Ticket) -> String {
        "\(ticket.status)|\(Int(ticket.updatedAt?.timeIntervalSince1970 ?? 0))"
    }
}

/// A screen to open from a tapped notification.
enum DeepLink: Hashable, Sendable {
    case ticket(String)
    case service(String)
    case billing

    var userInfo: [String: String] {
        switch self {
        case .ticket(let id): ["kind": "ticket", "id": id]
        case .service(let id): ["kind": "service", "id": id]
        case .billing: ["kind": "billing"]
        }
    }

    init?(kind: String?, id: String?) {
        switch kind {
        case "ticket": guard let id else { return nil }; self = .ticket(id)
        case "service": guard let id else { return nil }; self = .service(id)
        case "billing": self = .billing
        default: return nil
        }
    }
}

/// Shows notifications while the app is open and routes taps to the screen they're about.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    let open: @MainActor @Sendable (DeepLink) -> Void

    init(open: @escaping @MainActor @Sendable (DeepLink) -> Void) {
        self.open = open
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let link = DeepLink(kind: info["kind"] as? String, id: info["id"] as? String) else { return }
        await open(link)
    }
}
