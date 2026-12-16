import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    @State private var identifier = ""
    @State private var password = ""
    @State private var code = ""
    @State private var needsCode = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showForgotPassword = false
    @FocusState private var focus: Field?

    private enum Field { case identifier, password, code }

    private var canSubmit: Bool {
        !identifier.trimmed.isEmpty && !password.isEmpty && (!needsCode || !code.trimmed.isEmpty) && !isWorking
    }

    var body: some View {
        NavigationStack {
            FoldReader { fold in
                if let fold, fold.axis == .vertical {
                    // Open foldable: brand on one side of the fold, the form on the other.
                    HStack(spacing: 0) {
                        brand
                            .frame(width: fold.frame.minX)
                            .frame(maxHeight: .infinity)
                        Color.clear
                            .frame(width: fold.frame.width)
                        form(showsBrand: false)
                    }
                    .background(Color(.systemGroupedBackground))
                } else {
                    form(showsBrand: true)
                        .readableFormWidth()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .errorAlert($errorMessage)
            .sheet(isPresented: $showForgotPassword) {
                ForgotPasswordView(prefilledEmail: identifier.contains("@") ? identifier : "")
            }
            .onChange(of: needsCode) { _, isNeeded in
                if isNeeded { focus = .code }
            }
        }
    }

    private var brand: some View {
        VStack(spacing: 12) {
            VaultMark(height: 56)
            Text("VaultScope")
                .font(.largeTitle.weight(.bold))
            Text("Sign in to manage your services.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    private func form(showsBrand: Bool) -> some View {
        Form {
            if showsBrand {
                Section {
                    brand
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                TextField("Email or username", text: $identifier)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .identifier)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                    .disabled(needsCode)

                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(needsCode ? .next : .go)
                    .onSubmit { if needsCode { focus = .code } else { Task { await submit() } } }
                    .disabled(needsCode)
            }

            if needsCode {
                Section {
                    TextField("Authentication code", text: $code)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .code)
                        .submitLabel(.go)
                        .onSubmit { Task { await submit() } }
                } header: {
                    Text("Two-Factor Authentication")
                } footer: {
                    Text("Enter the 6-digit code from your authenticator app, or one of your recovery codes.")
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text(needsCode ? "Verify" : "Sign In")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }

            Section {
                if needsCode {
                    Button("Use a Different Account") {
                        needsCode = false
                        code = ""
                        password = ""
                        focus = .identifier
                    }
                } else {
                    Button("Forgot Password?") { showForgotPassword = true }
                }
                Link("Create an Account", destination: URL(string: "https://vaultscope.de/register")!)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func submit() async {
        guard canSubmit else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let outcome = try await APIClient.shared.login(
                identifier: identifier.trimmed,
                password: password,
                code: needsCode ? code.trimmed : nil
            )
            switch outcome {
            case .needsCode:
                needsCode = true
            case .signedIn(let token, _):
                await app.signedIn(token: token)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct ForgotPasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State var prefilledEmail: String
    @State private var isWorking = false
    @State private var sent = false
    @State private var errorMessage: String?

    init(prefilledEmail: String) {
        _prefilledEmail = State(initialValue: prefilledEmail)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email address", text: $prefilledEmail)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(sent)
                } footer: {
                    if sent {
                        Text("If an account exists for this address, we've sent a link to reset the password. It's valid for 1 hour. Check your spam folder too.")
                    } else {
                        Text("We'll email you a link to choose a new password.")
                    }
                }

                if !sent {
                    Section {
                        Button {
                            Task { await send() }
                        } label: {
                            HStack {
                                Spacer()
                                if isWorking { ProgressView() } else { Text("Send Reset Link").fontWeight(.semibold) }
                                Spacer()
                            }
                        }
                        .disabled(prefilledEmail.trimmed.isEmpty || isWorking)
                    }
                }
            }
            .navigationTitle("Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }
                }
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium])
    }

    private func send() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.forgotPassword(email: prefilledEmail.trimmed)
            sent = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
