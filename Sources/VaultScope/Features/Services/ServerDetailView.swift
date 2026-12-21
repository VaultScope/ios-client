import SwiftUI

/// Cloud VPS and dedicated servers.
struct ServerDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.serviceRemoved) private var serviceRemoved

    @State private var controller: ServiceController
    @State private var showReinstall = false
    @State private var ipmi: IPMIAccess?
    @State private var isLoadingIPMI = false
    @State private var ipmiError: String?

    init(service: Service) {
        _controller = State(initialValue: ServiceController(service))
    }

    private var product: Product? { app.product(for: controller.service) }

    var body: some View {
        @Bindable var c = controller
        let service = c.service

        List {
            ServiceInfoSection(service: service, product: product)

            let specs = specRows(service)
            if !specs.isEmpty {
                Section("Specifications") {
                    ForEach(specs) { row in ValueRow(row.label, row.value) }
                }
            }

            if !service.isTerminated {
                PowerSection(
                    canStart: service.isRunning,
                    canStop: service.isRunning,
                    busy: c.busyPower
                ) { action in
                    Task { await c.power(action) }
                }

                Section("Access") {
                    NavigationLink {
                        ServerCredentialsView(service: service)
                    } label: {
                        Label("Login Credentials", systemImage: "key")
                    }

                    if service.kind == .dedicated {
                        Button {
                            Task { await openIPMI() }
                        } label: {
                            HStack {
                                Label("Remote Console (IPMI)", systemImage: "display")
                                Spacer()
                                if isLoadingIPMI { ProgressView() }
                            }
                        }
                        .disabled(isLoadingIPMI || !service.isRunning)
                    }
                }

                Section {
                    Button("Reinstall Operating System…", systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                        showReinstall = true
                    }
                    .disabled(c.isWorking || !service.isRunning)
                } footer: {
                    Text("Wipes the server and installs a fresh copy of \(osName(service)). All data on it is lost.")
                }
            }

            LifecycleSection(controller: c)
        }
        .navigationTitle(service.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await c.refresh() }
        .task { await c.refresh() }
        .onDisappear { c.stopFollowUp() }
        .errorAlert($c.errorMessage)
        .errorAlert($ipmiError)
        .sensoryFeedback(.success, trigger: c.successCount)
        .onChange(of: c.deleted) { _, isDeleted in
            if isDeleted {
                serviceRemoved(c.service.id)
                dismiss()
            }
        }
        .confirmationDialog("Reinstall Operating System?", isPresented: $showReinstall, titleVisibility: .visible) {
            Button("Reinstall \(osName(service))", role: .destructive) {
                Task { await c.reinstall(os: osTemplate(service)) }
            }
        } message: {
            Text("All data on this server will be erased.")
        }
        .sheet(item: $ipmi) { access in
            IPMISheet(access: access)
        }
    }

    private func specRows(_ service: Service) -> [DetailRow] {
        var rows = product?.specRows ?? []
        let osLabel = String(localized: "Operating System")
        if let os = service.config["os_template"].text, !rows.contains(where: { $0.label == osLabel }) {
            rows.append(DetailRow(osLabel, os))
        }
        return rows
    }

    private func osTemplate(_ service: Service) -> String {
        service.config["os_template"].text ?? service.config["os"].text ?? "debian-12"
    }

    private func osName(_ service: Service) -> String {
        osTemplate(service)
    }

    private func openIPMI() async {
        isLoadingIPMI = true
        defer { isLoadingIPMI = false }
        do {
            let json = try await APIClient.shared.ipmiSession(serviceID: controller.service.id)
            ipmi = IPMIAccess(json: json)
        } catch is CancellationError {
        } catch {
            ipmiError = error.localizedDescription
        }
    }
}

struct IPMIAccess: Identifiable {
    let id = UUID()
    let json: JSONValue

    var url: URL? {
        guard let text = json["url"].text, let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }
    var username: String { json["username"].text ?? "admin" }
    var password: String? { json["password"].text }
}

private struct IPMISheet: View {
    @Environment(\.dismiss) private var dismiss
    let access: IPMIAccess

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let url = access.url {
                        Link(destination: url) {
                            Label("Open Remote Console", systemImage: "safari")
                        }
                    }
                    ValueRow("Username", access.username, monospaced: true)
                    SecretRow(label: "Password") { access.password }
                } footer: {
                    Text("This session is temporary. Open the console and sign in with these credentials.")
                }
            }
            .navigationTitle("Remote Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct ServerCredentialsView: View {
    let service: Service
    @State private var credentials: Resource<ServiceCredentials>

    init(service: Service) {
        self.service = service
        let id = service.id
        _credentials = State(initialValue: Resource { try await APIClient.shared.credentials(serviceID: id) })
    }

    var body: some View {
        ResourceView(resource: credentials) { creds in
            List {
                Section {
                    ValueRow("Username", creds.username, monospaced: true)
                    SecretRow(label: "Password") { creds.password }
                } footer: {
                    Text("Change the password after your first sign-in.")
                }

                if !service.ip.isEmpty {
                    Section("Connect") {
                        ValueRow("SSH", "ssh \(creds.username)@\(service.ip)", monospaced: true)
                    }
                }
            }
        }
        .navigationTitle("Login Credentials")
        .navigationBarTitleDisplayMode(.inline)
        .task { await credentials.loadIfNeeded() }
    }
}
