import SwiftUI

struct SupportView: View {
    @Environment(AppModel.self) private var app
    @State private var tickets: Resource<[Ticket]>
    @State private var selection: String?
    @State private var showNew = false

    init() {
        _tickets = State(initialValue: Resource { try await APIClient.shared.tickets() })
    }

    var body: some View {
        AdaptiveSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
                    .navigationDestination(for: Service.self) { ServiceDetailView(service: $0) }
            }
            .id(selection)
        }
        .onChange(of: app.pendingLink, initial: true) { _, link in
            guard case .ticket(let id) = link else { return }
            selection = id
            app.pendingLink = nil
            Task { await tickets.load() }
        }
        .sheet(isPresented: $showNew) {
            NewTicketView { created in
                await tickets.load()
                selection = created.id
            }
        }
    }

    private var sidebar: some View {
        ResourceView(resource: tickets) { list in
            let open = list.filter { !$0.isClosed }.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            let closed = list.filter(\.isClosed).sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }

            List(selection: $selection) {
                if !open.isEmpty {
                    Section("Open") {
                        ForEach(open) { ticket in
                            NavigationLink(value: ticket.id) { TicketRow(ticket: ticket) }
                        }
                    }
                }
                if !closed.isEmpty {
                    Section("Closed") {
                        ForEach(closed) { ticket in
                            NavigationLink(value: ticket.id) { TicketRow(ticket: ticket) }
                        }
                    }
                }
            }
            .overlay {
                if list.isEmpty {
                    ContentUnavailableView {
                        Label("No Tickets", systemImage: "lifepreserver")
                    } description: {
                        Text("Need help? Open a ticket and our team will get back to you.")
                    } actions: {
                        Button("New Ticket") { showNew = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .navigationTitle("Support")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Ticket", systemImage: "square.and.pencil") { showNew = true }
            }
        }
        .refreshable { await tickets.load() }
        .task { await tickets.loadIfNeeded() }
        .onAppear {
            if tickets.hasLoaded { Task { await tickets.load() } }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selection {
            if let ticket = tickets.value?.first(where: { $0.id == selection }) {
                TicketDetailView(ticket: ticket)
            } else {
                ContentUnavailableView("Ticket Unavailable", systemImage: "lifepreserver")
            }
        } else {
            ContentUnavailableView(
                "Select a Ticket",
                systemImage: "lifepreserver",
                description: Text("Choose a ticket to read and reply, or open a new one.")
            )
        }
    }
}

struct TicketRow: View {
    let ticket: Ticket

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ticket.subject)
                .font(.body)
                .lineLimit(2)
            HStack(spacing: 6) {
                StatusLabel(title: ticket.statusTitle, tone: ticket.tone)
                if let updated = ticket.updatedAt {
                    Text("· \(updated.relative)")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if !ticket.number.isEmpty {
                Text(ticket.number)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct NewTicketView: View {
    @Environment(\.dismiss) private var dismiss
    let onCreated: (Ticket) async -> Void

    @State private var subject = ""
    @State private var message = ""
    @State private var category = "support"
    @State private var priority = "normal"
    @State private var serviceID: String?
    @State private var services: [Service] = []
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var canSend: Bool { !subject.trimmed.isEmpty && !message.trimmed.isEmpty && !isWorking }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Subject", text: $subject)
                }

                Section("Message") {
                    TextEditor(text: $message)
                        .frame(minHeight: 140)
                }

                Section {
                    Picker("Category", selection: $category) {
                        Text("Support").tag("support")
                        Text("Abuse Report").tag("abuse")
                        Text("DMCA").tag("dmca")
                    }
                    Picker("Priority", selection: $priority) {
                        Text("Low").tag("low")
                        Text("Normal").tag("normal")
                        Text("High").tag("high")
                        Text("Critical").tag("critical")
                    }
                    if !services.isEmpty {
                        Picker("Related Service", selection: $serviceID) {
                            Text("None").tag(String?.none)
                            ForEach(services) { service in
                                Text(service.displayName).tag(Optional(service.id))
                            }
                        }
                    }
                } footer: {
                    Text("You can attach screenshots after the ticket is created.")
                }
            }
            .navigationTitle("New Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await send() } }
                            .disabled(!canSend)
                    }
                }
            }
            .task { services = ((try? await APIClient.shared.services()) ?? []).filter { !$0.isTerminated } }
            .errorAlert($errorMessage)
        }
    }

    private func send() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let ticket = try await APIClient.shared.createTicket(
                subject: subject.trimmed,
                content: message.trimmed,
                category: category,
                priority: priority,
                serviceID: serviceID,
                attachments: []
            )
            dismiss()
            await onCreated(ticket)
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
