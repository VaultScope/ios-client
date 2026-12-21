import SwiftUI

struct SecurityView: View {
    @Environment(AppModel.self) private var app

    @State private var passkeys: Resource<[Passkey]>
    @State private var showDisableMFA = false
    @State private var errorMessage: String?
    @State private var pendingPasskey: Passkey?

    init() {
        _passkeys = State(initialValue: Resource { try await APIClient.shared.passkeys() })
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ChangePasswordView()
                } label: {
                    Label("Change Password", systemImage: "key")
                }
            }

            Section {
                if app.profile?.twoFactorEnabled == true {
                    LabeledContent("Two-Factor Authentication") {
                        Text("On").foregroundStyle(.green)
                    }
                    Button("Turn Off Two-Factor…", role: .destructive) { showDisableMFA = true }
                } else {
                    NavigationLink {
                        MFASetupView()
                    } label: {
                        LabeledContent("Two-Factor Authentication") {
                            Text("Off").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Two-Factor Authentication")
            } footer: {
                Text("Adds a one-time code from an authenticator app to every sign-in.")
            }

            Section {
                if let list = passkeys.value {
                    if list.isEmpty {
                        Text("No passkeys").foregroundStyle(.secondary)
                    }
                    ForEach(list) { passkey in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(passkey.name)
                            Text(passkeyDetail(passkey))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                pendingPasskey = passkey
                            }
                        }
                    }
                } else if passkeys.errorMessage == nil {
                    ProgressView()
                }
            } header: {
                Text("Passkeys")
            } footer: {
                Text("Add new passkeys from vaultscope.de in your browser. You can remove them here.")
            }

            Section {
                NavigationLink {
                    SftpPasswordView()
                } label: {
                    Label("App File Access Password", systemImage: "folder.badge.gearshape")
                }
            } footer: {
                Text("The SFTP password for the files of your apps and game servers.")
            }
        }
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .task { await passkeys.loadIfNeeded() }
        .refreshable {
            await passkeys.load()
            await app.refreshProfile()
        }
        .errorAlert($errorMessage)
        .sheet(isPresented: $showDisableMFA) {
            DisableMFASheet()
        }
        .confirmationDialog(
            "Remove Passkey?",
            isPresented: Binding(get: { pendingPasskey != nil }, set: { if !$0 { pendingPasskey = nil } }),
            titleVisibility: .visible,
            presenting: pendingPasskey
        ) { passkey in
            Button("Remove \(passkey.name)", role: .destructive) {
                Task { await remove(passkey) }
            }
        }
    }

    private func passkeyDetail(_ passkey: Passkey) -> String {
        if let used = passkey.lastUsedAt { return String(localized: "Last used \(used.relative)") }
        if let created = passkey.createdAt { return String(localized: "Added \(created.shortDate)") }
        return ""
    }

    private func remove(_ passkey: Passkey) async {
        do {
            try await APIClient.shared.deletePasskey(id: passkey.id)
            await passkeys.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Password

struct ChangePasswordView: View {
    @Environment(AppModel.self) private var app

    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var changed = 0
    @State private var showSignedOut = false

    private var mismatch: Bool { !confirm.isEmpty && new != confirm }
    private var canSave: Bool { !current.isEmpty && !new.isEmpty && new == confirm && !isWorking }

    var body: some View {
        Form {
            Section {
                SecureField("Current password", text: $current)
                    .textContentType(.password)
            }
            Section {
                SecureField("New password", text: $new)
                    .textContentType(.newPassword)
                SecureField("Confirm new password", text: $confirm)
                    .textContentType(.newPassword)
            } footer: {
                if mismatch {
                    Text("The passwords don't match.").foregroundStyle(.red)
                } else {
                    Text("For security, changing your password signs you out everywhere, including this device.")
                }
            }
        }
        .navigationTitle("Change Password")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isWorking {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(!canSave)
                }
            }
        }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: changed)
        .alert("Password Changed", isPresented: $showSignedOut) {
            Button("Sign In Again") { Task { await app.signOut() } }
        } message: {
            Text("Sign in with your new password to continue.")
        }
    }

    private func save() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.changePassword(current: current, new: new)
            changed += 1
            showSignedOut = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Two-factor

struct MFASetupView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    @State private var setup: MFASetup?
    @State private var code = ""
    @State private var recoveryCodes: [String]?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let recoveryCodes {
                recoveryView(recoveryCodes)
            } else if let setup {
                setupForm(setup)
            } else if errorMessage == nil {
                ProgressView()
            }
        }
        .navigationTitle("Two-Factor Setup")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(recoveryCodes != nil)
        .task { await loadSetup() }
        .errorAlert($errorMessage)
    }

    private func setupForm(_ setup: MFASetup) -> some View {
        Form {
            Section {
                if let url = URL(string: setup.url) {
                    Button("Open in Authenticator App", systemImage: "arrow.up.forward.app") {
                        openURL(url)
                    }
                }
                ValueRow("Setup Key", setup.secret, monospaced: true)
            } header: {
                Text("1. Add VaultScope")
            } footer: {
                Text("Open the link to add the account to your authenticator, or copy the setup key and enter it manually.")
            }

            Section {
                TextField("6-digit code", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                Button {
                    Task { await enable() }
                } label: {
                    HStack {
                        Text("Turn On")
                        Spacer()
                        if isWorking { ProgressView() }
                    }
                }
                .disabled(code.trimmed.count < 6 || isWorking)
            } header: {
                Text("2. Confirm")
            }
        }
    }

    private func recoveryView(_ codes: [String]) -> some View {
        List {
            Section {
                ForEach(codes, id: \.self) { code in
                    Text(code)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
            } header: {
                Text("Recovery Codes")
            } footer: {
                Text("Two-factor is on. Save these one-time codes somewhere safe. Each one signs you in if you lose your authenticator. They won't be shown again.")
            }

            Section {
                ShareLink(item: codes.joined(separator: "\n")) {
                    Label("Save or Share Codes", systemImage: "square.and.arrow.up")
                }
                Button("Done, Sign In Again") { Task { await app.signOut() } }
                    .fontWeight(.semibold)
            } footer: {
                Text("For security, you'll be signed out and asked for a code the next time you sign in.")
            }
        }
    }

    private func loadSetup() async {
        guard setup == nil else { return }
        do {
            setup = try await APIClient.shared.mfaSetup()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func enable() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await APIClient.shared.mfaEnable(code: code.trimmed)
            // No further API calls here: the session ends once two-factor is on,
            // and the recovery codes must stay on screen until the user has saved them.
            recoveryCodes = result.recoveryCodes
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct DisableMFASheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var usePassword = false
    @State private var code = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showSignedOut = false

    private var canSubmit: Bool {
        !(usePassword ? password.isEmpty : code.trimmed.isEmpty) && !isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Confirm with", selection: $usePassword) {
                        Text("Code").tag(false)
                        Text("Password").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    if usePassword {
                        SecureField("Account password", text: $password)
                            .textContentType(.password)
                    } else {
                        TextField("Authentication or recovery code", text: $code)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.oneTimeCode)
                    }
                } footer: {
                    Text("Turning off two-factor makes your account less secure.")
                }
            }
            .navigationTitle("Turn Off Two-Factor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Turn Off", role: .destructive) { Task { await submit() } }
                            .disabled(!canSubmit)
                    }
                }
            }
            .errorAlert($errorMessage)
            .alert("Two-Factor Turned Off", isPresented: $showSignedOut) {
                Button("Sign In Again") { Task { await app.signOut() } }
            } message: {
                Text("For security, you've been signed out. Sign in again to continue.")
            }
        }
        .presentationDetents([.medium])
    }

    private func submit() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.mfaDisable(
                code: usePassword ? nil : code.trimmed,
                password: usePassword ? password : nil
            )
            showSignedOut = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - SFTP password

struct SftpPasswordView: View {
    @State private var accountPassword = ""
    @State private var result: SftpPasswordReset?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var done = 0

    var body: some View {
        Form {
            if let result {
                Section {
                    ValueRow("Username", result.username, monospaced: true)
                    SecretRow(label: "Password") { result.password }
                } footer: {
                    Text("This is the only time the password is shown. Save it now.")
                }
            } else {
                Section {
                    SecureField("Account password", text: $accountPassword)
                        .textContentType(.password)
                } footer: {
                    Text("Confirm it's you to create a new file access password. The old one stops working.")
                }
                Section {
                    Button {
                        Task { await reset() }
                    } label: {
                        HStack {
                            Text("Create New Password")
                            Spacer()
                            if isWorking { ProgressView() }
                        }
                    }
                    .disabled(accountPassword.isEmpty || isWorking)
                }
            }
        }
        .navigationTitle("File Access Password")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: done)
    }

    private func reset() async {
        isWorking = true
        defer { isWorking = false }
        do {
            result = try await APIClient.shared.resetSftpPassword(currentPassword: accountPassword)
            accountPassword = ""
            done += 1
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
