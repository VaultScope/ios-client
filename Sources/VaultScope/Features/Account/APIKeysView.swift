import SwiftUI
import UserNotifications

/// Permission catalogue. Mirrors the website's `apiKeyPermissions.ts` and the API's `permissions.rs`.
enum KeyPermissions {
    struct Permission: Identifiable {
        let id: String
        let label: String
    }

    struct Group: Identifiable {
        let id: String
        let label: String
        let permissions: [Permission]
    }

    static let groups: [Group] = [
        Group(id: "services", label: String(localized: "Services"), permissions: [
            Permission(id: "services:read", label: String(localized: "View services")),
            Permission(id: "services:power", label: String(localized: "Power actions")),
            Permission(id: "services:manage", label: String(localized: "Manage lifecycle")),
        ]),
        Group(id: "ocd", label: String(localized: "OCD Apps"), permissions: [
            Permission(id: "ocd:read", label: String(localized: "View OCD")),
            Permission(id: "ocd:manage", label: String(localized: "Manage OCD")),
        ]),
        Group(id: "orders", label: String(localized: "Orders"), permissions: [
            Permission(id: "orders:ocd", label: String(localized: "Order OCD apps")),
            Permission(id: "orders:create", label: String(localized: "Order any product")),
        ]),
        Group(id: "billing", label: String(localized: "Billing"), permissions: [
            Permission(id: "billing:read", label: String(localized: "View billing")),
            Permission(id: "billing:pay", label: String(localized: "Pay and buy add-ons")),
        ]),
        Group(id: "support", label: String(localized: "Support"), permissions: [
            Permission(id: "tickets:read", label: String(localized: "Read tickets")),
            Permission(id: "tickets:write", label: String(localized: "Write tickets")),
        ]),
        Group(id: "account", label: String(localized: "Account"), permissions: [
            Permission(id: "account:read", label: String(localized: "View account")),
        ]),
    ]

    static let all: [String] = groups.flatMap { $0.permissions.map(\.id) }

    struct Preset: Identifiable {
        let id: String
        let label: String
        let detail: String
        let scopes: [String]
        let channels: Set<String>
    }

    static let presets: [Preset] = [
        Preset(id: "read-only", label: String(localized: "Read Only"),
               detail: String(localized: "See services, apps, invoices and tickets. Can't change anything."),
               scopes: ["account:read", "billing:read", "ocd:read", "services:read", "tickets:read"], channels: ["api", "mcp"]),
        Preset(id: "operate", label: String(localized: "Operate Services"),
               detail: String(localized: "Power actions, logs, environment and domains. No ordering or billing."),
               scopes: ["ocd:manage", "ocd:read", "services:power", "services:read"], channels: ["api", "mcp"]),
        Preset(id: "support", label: String(localized: "Support Only"),
               detail: String(localized: "Read and write tickets; sees services to reference them."),
               scopes: ["services:read", "tickets:read", "tickets:write"], channels: ["api", "mcp"]),
        Preset(id: "mcp", label: String(localized: "MCP Only (Full)"),
               detail: String(localized: "Everything, but only through the hosted VaultScope MCP server."),
               scopes: all, channels: ["mcp"]),
        Preset(id: "api", label: String(localized: "API Only (Full)"),
               detail: String(localized: "Everything, but only for direct REST calls."),
               scopes: all, channels: ["api"]),
    ]

    private static let legacy: [String: [String]] = [
        "full": all,
        "read": ["account:read", "services:read", "ocd:read", "billing:read", "tickets:read"],
        "services": ["account:read", "services:read", "services:power", "services:manage", "ocd:read", "ocd:manage", "billing:read", "tickets:read"],
        "support": ["tickets:read", "tickets:write", "services:read"],
    ]

    static func expand(_ scopes: [String]) -> Set<String> {
        var result = Set<String>()
        for scope in scopes {
            if let expanded = legacy[scope] { result.formUnion(expanded) } else { result.insert(scope) }
        }
        return result
    }

    /// Selecting everything collapses to the `full` scope, like the website.
    static func normalize(_ selected: Set<String>) -> [String] {
        if all.allSatisfy(selected.contains) { return ["full"] }
        return all.filter(selected.contains)
    }

    static func describe(_ scopes: [String]) -> String {
        if scopes.contains("full") { return String(localized: "Full access") }
        let labels = Dictionary(uniqueKeysWithValues: groups.flatMap { $0.permissions }.map { ($0.id, $0.label) })
        return scopes.map { labels[$0] ?? $0 }.joined(separator: ", ")
    }
}

struct APIKeysView: View {
    @State private var keys: Resource<[APIKey]>
    @State private var showCreate = false
    @State private var created: APIKey?
    @State private var pendingRevoke: APIKey?
    @State private var errorMessage: String?

    init() {
        _keys = State(initialValue: Resource { try await APIClient.shared.apiKeys() })
    }

    var body: some View {
        ResourceView(resource: keys) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView(
                        "No API Keys",
                        systemImage: "key",
                        description: Text("Keys let scripts, the Discord bot and AI tools use your account with limited permissions.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(list) { key in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(key.name).font(.body)
                            Text("\(key.keyPrefix)…")
                                .font(.subheadline.monospaced())
                                .foregroundStyle(.secondary)
                            Text(KeyPermissions.describe(key.scopes))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(footer(key))
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                        .swipeActions {
                            Button("Revoke", systemImage: "trash", role: .destructive) {
                                pendingRevoke = key
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("API Keys")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Key", systemImage: "plus") { showCreate = true }
            }
        }
        .refreshable { await keys.load() }
        .task { await keys.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sheet(isPresented: $showCreate) {
            CreateKeySheet { key in
                created = key
                await keys.load()
            }
        }
        .sheet(item: $created) { key in
            NewKeyTokenSheet(key: key)
        }
        .confirmationDialog(
            "Revoke API Key?",
            isPresented: Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } }),
            titleVisibility: .visible,
            presenting: pendingRevoke
        ) { key in
            Button("Revoke \(key.name)", role: .destructive) {
                Task { await revoke(key) }
            }
        } message: { _ in
            Text("Anything using this key stops working immediately.")
        }
    }

    private func footer(_ key: APIKey) -> String {
        var parts: [String] = []
        parts.append(key.channels.sorted().map { $0.uppercased() }.joined(separator: " + "))
        if let used = key.lastUsedAt { parts.append(String(localized: "Used \(used.relative)")) } else { parts.append(String(localized: "Never used")) }
        if let expires = key.expiresAt { parts.append(String(localized: "Expires \(expires.shortDate)")) }
        return parts.joined(separator: " · ")
    }

    private func revoke(_ key: APIKey) async {
        do {
            try await APIClient.shared.revokeAPIKey(id: key.id)
            await keys.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CreateKeySheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreated: (APIKey) async -> Void

    @State private var name = ""
    @State private var selected: Set<String> = Set(KeyPermissions.presets[0].scopes)
    @State private var channels: Set<String> = ["api", "mcp"]
    @State private var expiry = 90
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var canCreate: Bool {
        !name.trimmed.isEmpty && !selected.isEmpty && !channels.isEmpty && !isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                } footer: {
                    Text("For example \"Home automation\" or \"Discord bot\".")
                }

                Section {
                    ForEach(KeyPermissions.presets) { preset in
                        Button {
                            selected = Set(preset.scopes)
                            channels = preset.channels
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.label).foregroundStyle(.primary)
                                Text(preset.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Start From a Preset")
                }

                ForEach(KeyPermissions.groups) { group in
                    Section(group.label) {
                        ForEach(group.permissions) { permission in
                            Toggle(permission.label, isOn: binding(for: permission.id))
                        }
                    }
                }

                Section("Where It Can Be Used") {
                    Toggle("REST API", isOn: channelBinding("api"))
                    Toggle("MCP Server", isOn: channelBinding("mcp"))
                }

                Section("Expires") {
                    Picker("Expires", selection: $expiry) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                        Text("Never").tag(0)
                    }
                }
            }
            .navigationTitle("New API Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await create() } }
                            .disabled(!canCreate)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { isOn in
                if isOn { selected.insert(id) } else { selected.remove(id) }
            }
        )
    }

    private func channelBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { channels.contains(id) },
            set: { isOn in
                if isOn { channels.insert(id) } else { channels.remove(id) }
            }
        )
    }

    private func create() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let key = try await APIClient.shared.createAPIKey(
                name: name.trimmed,
                expiresInDays: expiry == 0 ? nil : expiry,
                scopes: KeyPermissions.normalize(selected),
                channels: channels.sorted()
            )
            dismiss()
            await onCreated(key)
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct NewKeyTokenSheet: View {
    @Environment(\.dismiss) private var dismiss
    let key: APIKey

    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(key.token ?? String(localized: "Unavailable"))
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    Button(copied ? "Copied" : "Copy Key", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = key.token
                        copied = true
                    }
                    if let token = key.token {
                        ShareLink(item: token) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text(key.name)
                } footer: {
                    Text("Copy this key now. For your security it won't be shown again.")
                }
            }
            .navigationTitle("Your New Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

// MARK: - Discord

struct DiscordView: View {
    @State private var status: Resource<DiscordStatus>
    @State private var confirmUnlink = false
    @State private var errorMessage: String?

    init() {
        _status = State(initialValue: Resource { try await APIClient.shared.discordStatus() })
    }

    var body: some View {
        ResourceView(resource: status) { value in
            List {
                if !value.available {
                    Section {
                        Text("Discord linking isn't available right now.")
                            .foregroundStyle(.secondary)
                    }
                } else if let username = value.username {
                    Section {
                        ValueRow("Linked Account", username)
                        if let linked = value.linkedAt { ValueRow("Linked", linked.shortDate) }
                        if let error = value.lastError, !error.isEmpty {
                            Text(error).font(.footnote).foregroundStyle(.orange)
                        }
                    } footer: {
                        Text("Your Discord roles update automatically with your VaultScope account.")
                    }
                    Section {
                        Button("Unlink Discord", role: .destructive) { confirmUnlink = true }
                    }
                } else {
                    Section {
                        Text("Link Discord to get customer roles on the VaultScope server.")
                        Link(destination: Website.url("/dashboard/discord")) {
                            Label("Link on vaultscope.de", systemImage: "safari")
                        }
                    } footer: {
                        Text("Linking needs a browser sign-in with Discord, so it happens on the website.")
                    }
                }
            }
        }
        .navigationTitle("Discord")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await status.load() }
        .task { await status.loadIfNeeded() }
        .errorAlert($errorMessage)
        .confirmationDialog("Unlink Discord?", isPresented: $confirmUnlink, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) { Task { await unlink() } }
        } message: {
            Text("You'll lose your VaultScope roles on Discord.")
        }
    }

    private func unlink() async {
        do {
            try await APIClient.shared.unlinkDiscord()
            await status.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Data & privacy

struct PrivacyView: View {
    @Environment(AppModel.self) private var app

    @State private var exportRequested = false
    @State private var isExporting = false
    @State private var showDelete = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Button {
                    Task { await requestExport() }
                } label: {
                    HStack {
                        Label("Request Data Export", systemImage: "square.and.arrow.down")
                        Spacer()
                        if isExporting { ProgressView() }
                    }
                }
                .disabled(isExporting)
            } footer: {
                Text("We'll email you a copy of the personal data we hold about you.")
            }

            Section {
                Link(destination: Website.url("/legal/privacy")) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
                Link(destination: Website.url("/legal/terms")) {
                    Label("Terms of Service", systemImage: "doc.text")
                }
            }

            Section {
                Button("Delete Account…", role: .destructive) { showDelete = true }
            } footer: {
                Text("Account deletion can't be undone. You need to cancel all active services first.")
            }
        }
        .navigationTitle("Data & Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
        .alert("Export Requested", isPresented: $exportRequested) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your data export is on its way to your email address.")
        }
        .sheet(isPresented: $showDelete) {
            DeleteAccountSheet()
        }
    }

    private func requestExport() async {
        isExporting = true
        defer { isExporting = false }
        do {
            try await APIClient.shared.requestDataExport()
            exportRequested = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct DeleteAccountSheet: View {
    private static let confirmWord = String(localized: "DELETE", comment: "Word the user types to confirm deleting the account")
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirmation = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var canDelete: Bool {
        !password.isEmpty && confirmation.trimmed.uppercased() == Self.confirmWord.uppercased() && !isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This permanently deletes your VaultScope account. Open invoices stay on record for legal reasons.")
                        .font(.subheadline)
                }
                Section {
                    SecureField("Account password", text: $password)
                        .textContentType(.password)
                    TextField("Type \(Self.confirmWord) to confirm", text: $confirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Delete", role: .destructive) { Task { await delete() } }
                            .disabled(!canDelete)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium])
    }

    private func delete() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.deleteAccount(password: password)
            dismiss()
            await app.signOut()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - App settings

struct AppSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationStatus: UNAuthorizationStatus?

    var body: some View {
        @Bindable var app = app

        List {
            Section {
                Toggle("Require \(BiometricAuth.methodName)", isOn: $app.appLockEnabled)
            } footer: {
                Text("Ask for \(BiometricAuth.methodName) whenever you open VaultScope.")
            }

            Section {
                Toggle("Notifications", isOn: $app.notificationsEnabled)
                if app.notificationsEnabled, notificationStatus == .denied {
                    Button("Allow in Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            } footer: {
                if app.notificationsEnabled, notificationStatus == .denied {
                    Text("Notifications are turned off for VaultScope in Settings.")
                } else {
                    Text("VaultScope checks your account in the background and tells you when support replies, a service is ready, suspended or ends, or an invoice is due or overdue. iOS decides how often the check runs.")
                }
            }

            Section {
                LabeledContent("Version", value: Self.versionText)
                Link(destination: Website.url()) {
                    Label("vaultscope.de", systemImage: "safari")
                }
                Link(destination: URL(string: "https://status.vaultscope.de")!) {
                    Label("Service Status", systemImage: "waveform.path.ecg")
                }
            }
        }
        .navigationTitle("App Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) { await refreshNotificationStatus() }
        .onChange(of: app.notificationsEnabled) { _, enabled in
            guard enabled else { return }
            Task {
                if await AccountWatch.authorizationStatus() == .notDetermined {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                }
                await refreshNotificationStatus()
            }
        }
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await AccountWatch.authorizationStatus()
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "2.1.0"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}
