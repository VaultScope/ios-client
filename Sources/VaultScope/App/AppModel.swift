import Foundation
import LocalAuthentication
import Observation
import UserNotifications

enum BiometricAuth {
    /// "Face ID", "Touch ID", "Optic ID", or "Passcode" when no biometry is enrolled.
    static var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "Passcode")
        }
    }

    /// Asks the system to authenticate. Biometrics first, with device passcode as fallback.
    /// Returns `true` when the device cannot authenticate at all, so nobody is ever locked out.
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

@Observable @MainActor
final class AppModel {
    enum Phase {
        case launching, signedOut, signedIn
    }

    enum Tab: Hashable {
        case home, services, support, account
    }

    nonisolated static let tokenAccount = "session-token"
    private static let lockKey = "appLockEnabled"

    var phase: Phase = .launching
    var profile: Profile?
    var isLocked = false
    private(set) var products: [String: Product] = [:]
    var selectedTab: Tab = .home
    /// A screen to open, set by a tapped notification. The tab that shows it clears it.
    var pendingLink: DeepLink?

    var notificationsEnabled: Bool = AccountWatch.isEnabled {
        didSet {
            AccountWatch.isEnabled = notificationsEnabled
            if notificationsEnabled {
                AccountWatch.schedule()
            } else {
                AccountWatch.reset()
            }
        }
    }

    var appLockEnabled: Bool = UserDefaults.standard.bool(forKey: AppModel.lockKey) {
        didSet { UserDefaults.standard.set(appLockEnabled, forKey: Self.lockKey) }
    }

    private var started = false

    // MARK: Launch

    func start() async {
        guard !started else { return }
        started = true

        await APIClient.shared.setUnauthorizedHandler { [weak self] in
            Task { @MainActor in self?.sessionExpired() }
        }

        guard let token = Keychain.read(Self.tokenAccount) else {
            phase = .signedOut
            return
        }
        await APIClient.shared.setToken(token)
        isLocked = appLockEnabled
        phase = .signedIn
        await refreshProfile()
        await loadCatalog()
        await AccountWatch.requestAuthorizationIfNeeded()
    }

    // MARK: Session

    func signedIn(token: String) async {
        Keychain.write(token, account: Self.tokenAccount)
        await APIClient.shared.setToken(token)
        isLocked = false
        phase = .signedIn
        await refreshProfile()
        await loadCatalog()
        await AccountWatch.requestAuthorizationIfNeeded()
    }

    func signOut() async {
        await APIClient.shared.logout()
        clearSession()
    }

    private func sessionExpired() {
        guard phase == .signedIn else { return }
        clearSession()
    }

    private func clearSession() {
        Keychain.delete(Self.tokenAccount)
        Task { await APIClient.shared.setToken(nil) }
        profile = nil
        isLocked = false
        selectedTab = .home
        pendingLink = nil
        AccountWatch.reset()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        phase = .signedOut
    }

    /// Opens the screen a tapped notification is about.
    func open(_ link: DeepLink) {
        guard phase == .signedIn else { return }
        switch link {
        case .ticket: selectedTab = .support
        case .service: selectedTab = .services
        case .billing: selectedTab = .account
        }
        pendingLink = link
    }

    func refreshProfile() async {
        if let latest = try? await APIClient.shared.profile() {
            profile = latest
        }
    }

    func loadCatalog() async {
        guard let list = try? await APIClient.shared.catalog() else { return }
        products = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func product(for service: Service) -> Product? {
        products[service.productId]
    }

    // MARK: App lock

    func lockIfNeeded() {
        guard appLockEnabled, phase == .signedIn else { return }
        isLocked = true
    }

    func unlock() async {
        guard isLocked else { return }
        if await BiometricAuth.authenticate(reason: String(localized: "Unlock VaultScope")) {
            isLocked = false
        }
    }
}
