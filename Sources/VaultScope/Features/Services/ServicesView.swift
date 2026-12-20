import SwiftUI

enum ServicesRoute: Hashable {
    case service(String)
    case groups
    case nodes
}

struct ServicesView: View {
    @Environment(AppModel.self) private var app
    @State private var services: Resource<[Service]>
    @State private var search = ""
    @State private var selection: ServicesRoute?

    init() {
        _services = State(initialValue: Resource { try await APIClient.shared.services() })
    }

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
            guard case .service(let id) = link else { return }
            selection = .service(id)
            app.pendingLink = nil
            Task { await services.load() }
        }
        .environment(\.serviceRemoved, ServiceRemovedAction { id in
            if selection == .service(id) { selection = nil }
            Task { await services.load() }
        })
    }

    private var sidebar: some View {
        ResourceView(resource: services) { list in
            let visible = filtered(list)
            List(selection: $selection) {
                ForEach(ServiceKind.allCases) { kind in
                    let items = visible.filter { $0.kind == kind }
                    if !items.isEmpty {
                        Section(kind.pluralTitle) {
                            ForEach(items) { service in
                                NavigationLink(value: ServicesRoute.service(service.id)) {
                                    ServiceRow(service: service, product: app.product(for: service))
                                }
                            }
                        }
                    }
                }

                if list.contains(where: { $0.kind.isContainer }) {
                    Section("App Hosting") {
                        NavigationLink(value: ServicesRoute.groups) {
                            Label("Groups", systemImage: "square.stack.3d.up")
                        }
                        NavigationLink(value: ServicesRoute.nodes) {
                            Label("Nodes", systemImage: "point.3.connected.trianglepath.dotted")
                        }
                    }
                }
            }
            .overlay {
                if list.isEmpty {
                    ContentUnavailableView(
                        "No Services Yet",
                        systemImage: "server.rack",
                        description: Text("Services you order on vaultscope.de appear here.")
                    )
                } else if visible.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .navigationTitle("Services")
        .searchable(text: $search, prompt: "Search services")
        .refreshable { await services.load() }
        .task { await services.loadIfNeeded() }
        .onAppear {
            if services.hasLoaded { Task { await services.load() } }
        }
        .onChange(of: services.value?.map(\.id)) { _, ids in
            // The selected service was removed elsewhere (for example on the website).
            if case .service(let id) = selection, let ids, !ids.contains(id) { selection = nil }
        }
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
        case .groups:
            OcdGroupsView()
        case .nodes:
            OcdNodesView()
        case nil:
            ContentUnavailableView(
                "Select a Service",
                systemImage: "server.rack",
                description: Text("Choose a service from the list to manage it.")
            )
        }
    }

    private func filtered(_ list: [Service]) -> [Service] {
        let query = search.trimmed.lowercased()
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.displayName.lowercased().contains(query)
                || $0.ip.contains(query)
                || $0.hostname.lowercased().contains(query)
                || ($0.ocdTemplateSlug ?? "").lowercased().contains(query)
        }
    }
}

struct ServiceRow: View {
    let service: Service
    let product: Product?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: service.kind.symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(service.displayName)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    StatusLabel(title: service.statusTitle, tone: service.tone)
                    if let detail {
                        Text("·")
                        Text(detail).lineLimit(1)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var detail: String? {
        if !service.ip.isEmpty { return service.ip }
        if !service.hostname.isEmpty { return service.hostname }
        return product?.name
    }
}

/// Picks the right management screen for a service.
struct ServiceDetailView: View {
    let service: Service

    var body: some View {
        switch service.kind {
        case .vps, .dedicated:
            ServerDetailView(service: service)
        case .ocd, .game:
            ContainerDetailView(service: service)
        case .storage:
            StorageDetailView(service: service)
        case .other:
            GenericServiceDetailView(service: service)
        }
    }
}
