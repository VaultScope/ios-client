import SwiftUI

/// Start / restart / stop / force stop. Stopping actions ask for confirmation first.
struct PowerSection: View {
    let canStart: Bool
    let canStop: Bool
    let busy: PowerAction?
    let perform: (PowerAction) -> Void

    @State private var pending: PowerAction?

    var body: some View {
        Section("Power") {
            ForEach(PowerAction.allCases, id: \.self) { action in
                let enabled = action == .start ? canStart : canStop
                Button(role: action == .kill ? .destructive : nil) {
                    if action == .stop || action == .kill {
                        pending = action
                    } else {
                        perform(action)
                    }
                } label: {
                    HStack {
                        Label(action.title, systemImage: action.symbol)
                        Spacer()
                        if busy == action { ProgressView() }
                    }
                }
                .disabled(busy != nil || !enabled)
            }
        }
        .confirmationDialog(
            pending == .kill ? "Force Stop?" : "Stop?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { action in
            Button(action.title, role: .destructive) { perform(action) }
        } message: { action in
            Text(action == .kill
                 ? "This cuts power immediately and can cause data loss."
                 : "The service shuts down gracefully and stays stopped until you start it again.")
        }
    }
}

/// Rename, cancel and delete.
struct LifecycleSection: View {
    @Bindable var controller: ServiceController

    @State private var showRename = false
    @State private var renameText = ""
    @State private var showCancel = false
    @State private var showDelete = false

    private var service: Service { controller.service }

    var body: some View {
        Section {
            Button("Rename", systemImage: "pencil") {
                renameText = service.name
                showRename = true
            }

            if service.cancelAtPeriodEnd, !service.isTerminated {
                Button("Keep This Service", systemImage: "arrow.uturn.backward") {
                    Task { await controller.uncancel() }
                }
            } else if !service.isTerminated {
                Button("Cancel Service…", systemImage: "calendar.badge.minus", role: .destructive) {
                    showCancel = true
                }
            }

            Button("Delete Service…", systemImage: "trash", role: .destructive) {
                showDelete = true
            }
        } header: {
            Text("Manage")
        } footer: {
            if service.cancelAtPeriodEnd, !service.isTerminated {
                if let due = service.nextDue {
                    Text("This service is cancelled and ends on \(due.shortDate). You can keep it until then.")
                } else {
                    Text("This service is cancelled and ends at the end of the billing period.")
                }
            }
        }
        .disabled(controller.isWorking)
        .alert("Rename Service", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Save") { Task { await controller.rename(to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Cancel Service", isPresented: $showCancel, titleVisibility: .visible) {
            Button("Cancel at End of Billing Period") {
                Task { await controller.cancel(immediately: false) }
            }
            Button("Cancel Immediately", role: .destructive) {
                Task { await controller.cancel(immediately: true) }
            }
            Button("Keep Service", role: .cancel) {}
        } message: {
            Text("Cancelling at the end of the period keeps the service running until it's due. Cancelling immediately ends it now.")
        }
        .alert("Delete \(service.displayName)?", isPresented: $showDelete) {
            Button("Delete", role: .destructive) { Task { await controller.delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The service and its data are permanently deleted. This can't be undone.")
        }
    }
}

/// The common facts about a service.
struct ServiceInfoSection: View {
    let service: Service
    let product: Product?

    var body: some View {
        Section("Details") {
            LabeledContent("Status") {
                StatusLabel(title: service.statusTitle, tone: service.tone)
            }
            if let product {
                ValueRow("Plan", product.name)
            }
            if !service.ip.isEmpty {
                ValueRow("IP Address", service.ip, monospaced: true)
            }
            if !service.hostname.isEmpty {
                ValueRow("Hostname", service.hostname, monospaced: true)
            }
            if service.price.value > 0 {
                ValueRow("Price", service.price.formatted)
            }
            if let due = service.nextDue {
                ValueRow(service.cancelAtPeriodEnd ? "Ends" : "Next Renewal", due.shortDate)
            }
            if service.isTrial, let ends = service.trialEndsAt {
                ValueRow("Trial Ends", ends.shortDate)
            }
            if service.orderState != "active", !service.orderState.isEmpty {
                ValueRow("Order", service.orderState.displayText)
            }
            if let note = service.orderStateNote {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
            if let created = service.createdAt {
                ValueRow("Created", created.shortDate)
            }
        }
    }
}

/// A password shown masked until the user reveals it. Fetched on demand.
struct SecretRow: View {
    let label: LocalizedStringKey
    let load: () async throws -> String?

    @State private var secret: String?
    @State private var isRevealed = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 12) {
                if isLoading {
                    ProgressView()
                } else {
                    Text(isRevealed ? (secret ?? String(localized: "Not available")) : "••••••••••")
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
                Button(isRevealed ? "Hide" : "Show", systemImage: isRevealed ? "eye.slash" : "eye") {
                    Task { await toggle() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                Task {
                    if secret == nil { await fetch() }
                    if let secret { UIPasteboard.general.string = secret }
                }
            }
        }
        .errorAlert($errorMessage)
    }

    private func toggle() async {
        if isRevealed {
            isRevealed = false
            return
        }
        if secret == nil { await fetch() }
        isRevealed = true
    }

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }
        do {
            secret = try await load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
