import SwiftUI

/// SFTP storage boxes.
struct StorageDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.serviceRemoved) private var serviceRemoved
    @State private var controller: ServiceController

    private static let host = "sftp.vaultscope.de"
    private static let port = 2022

    init(service: Service) {
        _controller = State(initialValue: ServiceController(service))
    }

    var body: some View {
        @Bindable var c = controller
        let service = c.service
        let username = service.providerResourceId.isEmpty ? "vs_\(service.id.prefix(8))" : service.providerResourceId
        let quota = service.quotaGb ?? service.config["storage_gb"].int ?? app.product(for: service)?.specs["storage_gb"].int

        List {
            ServiceInfoSection(service: service, product: app.product(for: service))

            if let quota {
                Section("Storage") {
                    ValueRow("Quota", "\(quota) GB")
                }
            }

            Section {
                ValueRow("Host", Self.host, monospaced: true)
                ValueRow("Port", String(Self.port), monospaced: true)
                ValueRow("Username", username, monospaced: true)
                SecretRow(label: "Password") {
                    try await APIClient.shared.credentials(serviceID: service.id).password
                }
                ValueRow("Command", "sftp -P \(Self.port) \(username)@\(Self.host)", monospaced: true)
            } header: {
                Text("Connection")
            } footer: {
                Text("Use any SFTP client, such as Transmit, Cyberduck or the Files app with an SFTP provider.")
            }

            LifecycleSection(controller: c)
        }
        .navigationTitle(service.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await c.refresh() }
        .task { await c.refresh() }
        .errorAlert($c.errorMessage)
        .sensoryFeedback(.success, trigger: c.successCount)
        .onChange(of: c.deleted) { _, isDeleted in
            if isDeleted {
                serviceRemoved(c.service.id)
                dismiss()
            }
        }
    }
}

/// Fallback for services of an unrecognised kind.
struct GenericServiceDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.serviceRemoved) private var serviceRemoved
    @State private var controller: ServiceController

    init(service: Service) {
        _controller = State(initialValue: ServiceController(service))
    }

    var body: some View {
        @Bindable var c = controller

        List {
            ServiceInfoSection(service: c.service, product: app.product(for: c.service))
            LifecycleSection(controller: c)
        }
        .navigationTitle(c.service.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await c.refresh() }
        .task { await c.refresh() }
        .errorAlert($c.errorMessage)
        .sensoryFeedback(.success, trigger: c.successCount)
        .onChange(of: c.deleted) { _, isDeleted in
            if isDeleted {
                serviceRemoved(c.service.id)
                dismiss()
            }
        }
    }
}
