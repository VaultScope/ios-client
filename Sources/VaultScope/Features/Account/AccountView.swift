import SwiftUI

enum AccountPage: Hashable {
    case profile, billing, activity, security, apiKeys, discord, privacy, settings
}

struct AccountView: View {
    @Environment(AppModel.self) private var app
    @State private var selection: AccountPage?
    @State private var confirmSignOut = false

    var body: some View {
        AdaptiveSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
            }
            .id(selection)
        }
        .onChange(of: app.pendingLink, initial: true) { _, link in
            guard link == .billing else { return }
            selection = .billing
            app.pendingLink = nil
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            if let profile = app.profile {
                Section {
                    NavigationLink(value: AccountPage.profile) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.displayName)
                                .font(.headline)
                            Text(profile.email)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section {
                NavigationLink(value: AccountPage.billing) {
                    Label("Billing & Invoices", systemImage: "creditcard")
                }
                NavigationLink(value: AccountPage.activity) {
                    Label("Activity", systemImage: "clock.arrow.circlepath")
                }
            }

            Section {
                NavigationLink(value: AccountPage.security) {
                    Label("Security", systemImage: "lock.shield")
                }
                NavigationLink(value: AccountPage.apiKeys) {
                    Label("API Keys", systemImage: "key")
                }
                NavigationLink(value: AccountPage.discord) {
                    Label("Discord", systemImage: "bubble.left.and.bubble.right")
                }
            }

            Section {
                NavigationLink(value: AccountPage.privacy) {
                    Label("Data & Privacy", systemImage: "hand.raised")
                }
                NavigationLink(value: AccountPage.settings) {
                    Label("App Settings", systemImage: "gearshape")
                }
            }

            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            }
        }
        .navigationTitle("Account")
        .modifier(DefaultSplitSelection(selection: $selection, value: .profile))
        .task { await app.refreshProfile() }
        .refreshable { await app.refreshProfile() }
        .confirmationDialog("Sign Out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                Task { await app.signOut() }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .profile: ProfileEditView()
        case .billing: BillingView()
        case .activity: ActivityView()
        case .security: SecurityView()
        case .apiKeys: APIKeysView()
        case .discord: DiscordView()
        case .privacy: PrivacyView()
        case .settings: AppSettingsView()
        case nil:
            ContentUnavailableView("Select a Setting", systemImage: "person.crop.circle")
        }
    }
}

// MARK: - Profile

private struct ProfileDraft: Equatable {
    var username = ""
    var name = ""
    var phone = ""
    var company = ""
    var address = ""
    var postalCode = ""
    var city = ""
    var country = ""
    var vatId = ""

    init() {}

    init(_ profile: Profile) {
        username = profile.username
        name = profile.name
        phone = profile.phone
        company = profile.company
        address = profile.address
        postalCode = profile.postalCode
        city = profile.city
        country = profile.country
        vatId = profile.vatId
    }

    /// Only the fields that differ from `original`.
    func changes(from original: ProfileDraft) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        func add(_ key: String, _ new: String, _ old: String) {
            if new.trimmed != old.trimmed { result[key] = .string(new.trimmed) }
        }
        add("username", username, original.username)
        add("name", name, original.name)
        add("phone", phone, original.phone)
        add("company", company, original.company)
        add("address", address, original.address)
        add("postal_code", postalCode, original.postalCode)
        add("city", city, original.city)
        add("country", country, original.country)
        add("vat_id", vatId, original.vatId)
        return result
    }
}

struct ProfileEditView: View {
    @Environment(AppModel.self) private var app

    @State private var draft = ProfileDraft()
    @State private var original = ProfileDraft()
    @State private var isLoaded = false
    @State private var isSaving = false
    @State private var isCheckingVAT = false
    @State private var vatMessage: String?
    @State private var errorMessage: String?
    @State private var saved = 0

    private var isDirty: Bool { !draft.changes(from: original).isEmpty }

    var body: some View {
        Form {
            Section("Contact") {
                TextField("Name", text: $draft.name)
                    .textContentType(.name)
                TextField("Username", text: $draft.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                if let profile = app.profile {
                    LabeledContent("Email") {
                        HStack(spacing: 6) {
                            Text(profile.email)
                                .foregroundStyle(.secondary)
                            if !profile.emailVerified {
                                Text("Unverified").foregroundStyle(.orange)
                            }
                        }
                    }
                }
                TextField("Phone", text: $draft.phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }

            Section("Billing Address") {
                TextField("Company (optional)", text: $draft.company)
                    .textContentType(.organizationName)
                TextField("Street and number", text: $draft.address)
                    .textContentType(.streetAddressLine1)
                TextField("Postal code", text: $draft.postalCode)
                    .textContentType(.postalCode)
                TextField("City", text: $draft.city)
                    .textContentType(.addressCity)
                TextField("Country", text: $draft.country)
                    .textContentType(.countryName)
            }

            Section {
                TextField("VAT ID", text: $draft.vatId)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button {
                    Task { await verifyVAT() }
                } label: {
                    HStack {
                        Text("Verify VAT ID")
                        Spacer()
                        if isCheckingVAT { ProgressView() }
                    }
                }
                .disabled(draft.vatId.trimmed.count < 4 || isCheckingVAT)

                if app.profile?.vatVerified == true, draft.vatId == original.vatId {
                    Label("Verified", systemImage: "checkmark.seal")
                        .foregroundStyle(.green)
                }
                if let vatMessage {
                    Text(vatMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("VAT")
            } footer: {
                Text("Valid EU VAT IDs are used on your invoices.")
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(!isDirty)
                }
            }
        }
        .task { await load() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: saved)
    }

    private func load() async {
        guard !isLoaded else { return }
        if app.profile == nil { await app.refreshProfile() }
        guard let profile = app.profile else { return }
        draft = ProfileDraft(profile)
        original = draft
        isLoaded = true
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let changes = draft.changes(from: original)
        do {
            let updated = try await APIClient.shared.updateProfile(changes)
            app.profile = updated
            draft = ProfileDraft(updated)
            original = draft
            saved += 1
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verifyVAT() async {
        isCheckingVAT = true
        defer { isCheckingVAT = false }
        do {
            let result = try await APIClient.shared.verifyVAT(draft.vatId.trimmed)
            vatMessage = result.valid
                ? String(localized: "Valid") + (result.companyName.map { " · \($0)" } ?? "")
                : result.message
            await app.refreshProfile()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
