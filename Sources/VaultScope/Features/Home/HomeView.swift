import SwiftUI

enum HomeRoute: Hashable {
    case service(String)
    case ticket(String)
    case invoices
    case billing
    case activity
}

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var selection: HomeRoute?

    @State private var services: Resource<[Service]>
    @State private var tickets: Resource<[Ticket]>
    @State private var billing: Resource<BillingSummary>
    @State private var activity: Resource<[ActivityEntry]>

    init() {
        _services = State(initialValue: Resource { try await APIClient.shared.services() })
        _tickets = State(initialValue: Resource { try await APIClient.shared.tickets() })
        _billing = State(initialValue: Resource { try await APIClient.shared.billing() })
        _activity = State(initialValue: Resource { try await APIClient.shared.recentActivity(limit: 5) })
    }

    private var activeServices: [Service] { (services.value ?? []).filter { !$0.isTerminated } }
    private var suspended: [Service] { activeServices.filter { $0.status == "suspended" } }
    private var cancelling: [Service] { activeServices.filter(\.cancelAtPeriodEnd) }
    private var waitingTickets: [Ticket] { (tickets.value ?? []).filter(\.awaitsCustomer) }
    private var isInitialLoad: Bool { !services.hasLoaded && services.errorMessage == nil }
    private var hasAttention: Bool {
        (billing.value?.overdueInvoices ?? 0) > 0 || !suspended.isEmpty || !waitingTickets.isEmpty || !cancelling.isEmpty
    }

    var body: some View {
        AdaptiveSplitView {
            dashboard
        } detail: {
            NavigationStack {
                detail
                    .navigationDestination(for: Service.self) { ServiceDetailView(service: $0) }
            }
            .id(selection)
        }
        .environment(\.serviceRemoved, ServiceRemovedAction { id in
            if selection == .service(id) { selection = nil }
            Task { await services.load() }
        })
    }

    private var dashboard: some View {
        List(selection: $selection) {
            if isInitialLoad {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowBackground(Color.clear)
            } else if let message = services.errorMessage, !services.hasLoaded {
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await reload() } }
                }
                .listRowBackground(Color.clear)
            } else {
                content
            }
        }
        .navigationTitle(greeting)
        .refreshable { await reload() }
        .task { await reload() }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .service(let id):
            if let service = services.value?.first(where: { $0.id == id }) {
                ServiceDetailView(service: service)
            } else {
                ContentUnavailableView("Service Unavailable", systemImage: "server.rack")
            }
        case .ticket(let id):
            if let ticket = tickets.value?.first(where: { $0.id == id }) {
                TicketDetailView(ticket: ticket)
            } else {
                ContentUnavailableView("Ticket Unavailable", systemImage: "lifepreserver")
            }
        case .invoices:
            InvoicesView()
        case .billing:
            BillingView()
        case .activity:
            ActivityView()
        case nil:
            ContentUnavailableView(
                "Nothing Selected",
                systemImage: "house",
                description: Text("Choose an item from your overview to see the details.")
            )
        }
    }

    private var greeting: String {
        if let first = app.profile?.name.split(separator: " ").first {
            return String(localized: "Hello, \(String(first))")
        }
        return String(localized: "Home")
    }

    @ViewBuilder
    private var content: some View {
        if hasAttention {
            Section("Needs Attention") {
                if let summary = billing.value, summary.overdueInvoices > 0 {
                    NavigationLink(value: HomeRoute.invoices) {
                        AttentionRow(
                            symbol: "exclamationmark.triangle",
                            tint: .red,
                            title: summary.overdueInvoices == 1 ? String(localized: "1 overdue invoice") : String(localized: "\(summary.overdueInvoices) overdue invoices"),
                            detail: String(localized: "\(summary.amountDue.formatted) due")
                        )
                    }
                }
                ForEach(suspended) { service in
                    NavigationLink(value: HomeRoute.service(service.id)) {
                        AttentionRow(symbol: "pause.circle", tint: .orange, title: String(localized: "\(service.displayName) is suspended"), detail: String(localized: "Open to see why"))
                    }
                }
                ForEach(waitingTickets) { ticket in
                    NavigationLink(value: HomeRoute.ticket(ticket.id)) {
                        AttentionRow(symbol: "bubble.left", tint: .blue, title: String(localized: "Support is waiting for you"), detail: ticket.subject)
                    }
                }
                ForEach(cancelling) { service in
                    NavigationLink(value: HomeRoute.service(service.id)) {
                        AttentionRow(symbol: "calendar.badge.clock", tint: .orange, title: String(localized: "\(service.displayName) is ending"), detail: String(localized: "Cancelled at the end of the billing period"))
                    }
                }
            }
        }

        Section("Services") {
            if activeServices.isEmpty {
                Text("You don't have any services yet. You can order from vaultscope.de.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kinds, id: \.kind) { entry in
                    LabeledContent {
                        Text(entry.running == entry.total ? "\(entry.total)" : "\(entry.running) of \(entry.total) running")
                    } label: {
                        Label(entry.kind.pluralTitle, systemImage: entry.kind.symbol)
                    }
                }
            }
        }

        if let summary = billing.value {
            Section("Billing") {
                ValueRow("Amount Due", summary.amountDue.formatted)
                if let next = summary.nextCharge {
                    ValueRow("Next Charge", DateParsing.parse(next)?.shortDate ?? next)
                }
                NavigationLink(value: HomeRoute.billing) {
                    Text("Billing & Invoices")
                }
            }
        }

        if let entries = activity.value, !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.target.isEmpty ? entry.action.displayText : "\(entry.action.displayText) · \(entry.target)")
                            .lineLimit(2)
                        if let date = entry.createdAt {
                            Text(date.relative)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink(value: HomeRoute.activity) {
                    Text("All Activity")
                }
            } header: {
                Text("Recent Activity")
            }
        }
    }

    private var kinds: [(kind: ServiceKind, total: Int, running: Int)] {
        ServiceKind.allCases.compactMap { kind in
            let matching = activeServices.filter { $0.kind == kind }
            guard !matching.isEmpty else { return nil }
            return (kind, matching.count, matching.filter(\.isRunning).count)
        }
    }

    private func reload() async {
        async let a: Void = services.load()
        async let b: Void = tickets.load()
        async let c: Void = billing.load()
        async let d: Void = activity.load()
        _ = await (a, b, c, d)
    }
}

private struct AttentionRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
