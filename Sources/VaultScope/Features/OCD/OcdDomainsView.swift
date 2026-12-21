import SwiftUI

struct OcdDomainsView: View {
    let service: Service

    @State private var overview: Resource<OcdDomainsOverview>
    @State private var showAdd = false
    @State private var errorMessage: String?
    @State private var workingID: String?
    @State private var pendingDelete: OcdDomain?
    @State private var feedback = 0

    init(service: Service) {
        self.service = service
        let id = service.id
        _overview = State(initialValue: Resource { try await APIClient.shared.ocdDomains(serviceID: id) })
    }

    var body: some View {
        ResourceView(resource: overview) { data in
            List {
                if data.domains.isEmpty {
                    ContentUnavailableView(
                        "No Domains",
                        systemImage: "globe",
                        description: Text("Add a VaultScope subdomain or your own domain.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(data.domains) { domain in
                            DomainRow(domain: domain, isWorking: workingID == domain.id)
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        pendingDelete = domain
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if !domain.dnsVerified {
                                        Button("Verify", systemImage: "checkmark.seal") {
                                            Task { await verify(domain) }
                                        }
                                        .tint(.green)
                                    } else if !domain.isPrimary {
                                        Button("Make Primary", systemImage: "star") {
                                            Task { await makePrimary(domain) }
                                        }
                                        .tint(.orange)
                                    }
                                }
                                .contextMenu {
                                    if !domain.dnsVerified {
                                        Button("Verify DNS", systemImage: "checkmark.seal") {
                                            Task { await verify(domain) }
                                        }
                                    }
                                    if domain.dnsVerified, !domain.isPrimary {
                                        Button("Make Primary", systemImage: "star") {
                                            Task { await makePrimary(domain) }
                                        }
                                    }
                                    Button("Copy", systemImage: "doc.on.doc") {
                                        UIPasteboard.general.string = domain.domain
                                    }
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        pendingDelete = domain
                                    }
                                }
                        }
                    } footer: {
                        if let used = data.usedSubdomains, let total = data.totalSubdomainLimit {
                            Text("\(used) of \(total) subdomains in use across your account.")
                        }
                    }
                }
            }
        }
        .navigationTitle(service.kind == .game ? "Server Addresses" : "Domains")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Domain", systemImage: "plus") { showAdd = true }
            }
        }
        .refreshable { await overview.load() }
        .task { await overview.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .sheet(isPresented: $showAdd) {
            AddDomainSheet(service: service, subdomainBase: overview.value?.subdomainBase ?? "vaultscope.dev") {
                await overview.load()
            }
        }
        .confirmationDialog(
            "Delete Domain?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { domain in
            Button("Delete \(domain.domain)", role: .destructive) {
                Task { await delete(domain) }
            }
        }
    }

    private func verify(_ domain: OcdDomain) async {
        workingID = domain.id
        defer { workingID = nil }
        do {
            _ = try await APIClient.shared.ocdVerifyDomain(id: domain.id)
            feedback += 1
            await overview.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makePrimary(_ domain: OcdDomain) async {
        workingID = domain.id
        defer { workingID = nil }
        do {
            try await APIClient.shared.ocdSetPrimaryDomain(id: domain.id)
            feedback += 1
            await overview.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ domain: OcdDomain) async {
        workingID = domain.id
        defer { workingID = nil }
        do {
            try await APIClient.shared.ocdDeleteDomain(id: domain.id)
            feedback += 1
            await overview.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct DomainRow: View {
    let domain: OcdDomain
    let isWorking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(domain.domain)
                    .font(.body)
                    .textSelection(.enabled)
                Spacer()
                if isWorking { ProgressView() }
            }
            HStack(spacing: 6) {
                StatusLabel(
                    title: domain.dnsVerified ? String(localized: "Verified") : String(localized: "Needs DNS Setup"),
                    tone: domain.dnsVerified ? .good : .warning
                )
                if domain.isPrimary {
                    Text("· Primary")
                }
                Text(domain.isCustom ? "· Custom Domain" : "· Subdomain")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if !domain.dnsVerified, domain.isCustom, let name = domain.verificationName, let value = domain.verificationValue {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Add this TXT record at your DNS provider, then swipe right and tap Verify.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("\(name)\n\(value)")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct AddDomainSheet: View {
    @Environment(\.dismiss) private var dismiss
    let service: Service
    let subdomainBase: String
    let onAdded: () async -> Void

    @State private var isCustom = false
    @State private var name = ""
    @State private var port = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var canAdd: Bool { !name.trimmed.isEmpty && !isWorking }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $isCustom) {
                        Text("VaultScope Subdomain").tag(false)
                        Text("Custom Domain").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    TextField(isCustom ? "cloud.example.com" : "my-app", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Target port (optional)", text: $port)
                        .keyboardType(.numberPad)
                } header: {
                    Text(isCustom ? "Domain" : "Subdomain")
                } footer: {
                    if isCustom {
                        Text("You'll get a DNS record to add before the domain can be verified.")
                    } else {
                        Text("Your app will be reachable at \(name.trimmed.isEmpty ? "my-app" : name.trimmed).\(subdomainBase).")
                    }
                }
            }
            .navigationTitle("Add Domain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Add") { Task { await add() } }
                            .disabled(!canAdd)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium])
    }

    private func add() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.ocdCreateDomain(
                serviceID: service.id,
                domain: name.trimmed.lowercased(),
                custom: isCustom,
                targetPort: Int(port.trimmed)
            )
            await onAdded()
            dismiss()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
