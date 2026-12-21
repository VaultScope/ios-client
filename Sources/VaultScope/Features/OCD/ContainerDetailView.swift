import SwiftUI

/// OCD apps and game servers.
struct ContainerDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.serviceRemoved) private var serviceRemoved
    @Environment(\.openURL) private var openURL

    @State private var controller: ServiceController
    @State private var ports: Resource<[ServicePort]>
    @State private var domains: Resource<OcdDomainsOverview>
    @State private var showReinstall = false

    init(service: Service) {
        _controller = State(initialValue: ServiceController(service))
        let id = service.id
        _ports = State(initialValue: Resource { try await APIClient.shared.ports(serviceID: id) })
        _domains = State(initialValue: Resource { try await APIClient.shared.ocdDomains(serviceID: id) })
    }

    private var isGame: Bool { controller.service.kind == .game }

    var body: some View {
        @Bindable var c = controller
        let service = c.service
        let runtime = c.runtime

        List {
            ServiceInfoSection(service: service, product: app.product(for: service))

            if let runtime, runtime.isConfigured || runtime.state != nil {
                Section("Container") {
                    LabeledContent("State") {
                        StatusLabel(title: runtime.stateTitle, tone: runtime.isRunning ? .good : (runtime.isOffline ? .neutral : .warning))
                    }
                    if runtime.isSuspended {
                        Label("Suspended by the host. Contact support.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }

            connectionSection

            if !service.isTerminated {
                PowerSection(
                    canStart: service.isRunning && !(runtime?.isRunning ?? false),
                    canStop: service.isRunning && (runtime?.isRunning ?? true),
                    busy: c.busyPower
                ) { action in
                    Task { await c.power(action) }
                }

                Section("Manage") {
                    NavigationLink {
                        OcdDomainsView(service: service)
                    } label: {
                        Label(isGame ? "Server Addresses" : "Domains", systemImage: "globe")
                    }
                    NavigationLink {
                        OcdEnvironmentView(controller: c)
                    } label: {
                        Label("Environment Variables", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        OcdComposeView(controller: c)
                    } label: {
                        Label("Compose File", systemImage: "doc.plaintext")
                    }
                    NavigationLink {
                        OcdDatabasesView(service: service)
                    } label: {
                        Label("Databases", systemImage: "cylinder.split.1x2")
                    }
                    NavigationLink {
                        OcdLogsView(service: service)
                    } label: {
                        Label("Logs", systemImage: "text.alignleft")
                    }
                    NavigationLink {
                        OcdUpdatesView(service: service)
                    } label: {
                        Label("Version & Updates", systemImage: "arrow.down.circle")
                    }
                    NavigationLink {
                        OcdGroupPickerView(controller: c)
                    } label: {
                        Label("Group", systemImage: "square.stack.3d.up")
                    }
                    NavigationLink {
                        OcdExportView(service: service)
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    Button("Open in OCD Panel", systemImage: "safari") {
                        openURL(panelURL(runtime))
                    }
                    Button("Reinstall Container…", systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                        showReinstall = true
                    }
                    .disabled(c.isWorking)
                } footer: {
                    Text("Reinstalling resets the container to a fresh install. Files outside persistent volumes are lost.")
                }
            }

            LifecycleSection(controller: c)
        }
        .navigationTitle(service.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task { await reload() }
        .onDisappear { c.stopFollowUp() }
        .errorAlert($c.errorMessage)
        .sensoryFeedback(.success, trigger: c.successCount)
        .onChange(of: c.deleted) { _, isDeleted in
            if isDeleted {
                serviceRemoved(c.service.id)
                dismiss()
            }
        }
        .confirmationDialog("Reinstall Container?", isPresented: $showReinstall, titleVisibility: .visible) {
            Button("Reinstall", role: .destructive) {
                Task { await c.reinstallContainer() }
            }
        } message: {
            Text("The container is rebuilt from its template.")
        }
    }

    // MARK: Connection

    @ViewBuilder
    private var connectionSection: some View {
        if isGame {
            if let list = ports.value, !list.isEmpty {
                Section("Connect") {
                    ForEach(list) { port in
                        ValueRow(port.isPrimary ? String(localized: "Game Address") : port.role.displayText, "\(port.ip):\(port.port)", monospaced: true)
                    }
                }
            }
        } else if let overview = domains.value, !overview.domains.isEmpty {
            Section("Addresses") {
                ForEach(overview.domains) { domain in
                    if domain.dnsVerified, let url = URL(string: "https://\(domain.domain)") {
                        Link(destination: url) {
                            LabeledContent(domain.domain) {
                                Image(systemName: "arrow.up.right.square")
                            }
                        }
                    } else {
                        LabeledContent(domain.domain) {
                            Text("Pending DNS").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func reload() async {
        async let refresh: Void = controller.refresh()
        async let loadPorts: Void = isGame ? ports.load() : ()
        async let loadDomains: Void = isGame ? () : domains.load()
        _ = await (refresh, loadPorts, loadDomains)
    }

    private func panelURL(_ runtime: OcdRuntime?) -> URL {
        let base = runtime?.panelURL?.absoluteString ?? "https://ocd.vaultscope.de"
        let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
        return URL(string: "\(trimmed)/auth/oauth/redirect/authentik") ?? URL(string: "https://ocd.vaultscope.de")!
    }
}
