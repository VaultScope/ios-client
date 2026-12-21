import SwiftUI

// MARK: - Databases

struct OcdDatabasesView: View {
    let service: Service

    @State private var data: Resource<OcdDatabases>
    @State private var showAdd = false
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var pendingDelete: OcdDatabase?
    @State private var feedback = 0

    init(service: Service) {
        self.service = service
        let id = service.id
        _data = State(initialValue: Resource { try await APIClient.shared.ocdDatabases(serviceID: id) })
    }

    var body: some View {
        ResourceView(resource: data) { value in
            List {
                if value.databases.isEmpty {
                    ContentUnavailableView(
                        "No Databases",
                        systemImage: "cylinder.split.1x2",
                        description: Text("Create a database for this app.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(value.databases) { database in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(database.database)
                                .font(.body.monospaced())
                            Text("User \(database.username) · Remote \(database.remote.isEmpty ? "%" : database.remote)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !database.host.isEmpty {
                                Text("Host \(database.host)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDelete = database
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button("Rotate Password", systemImage: "key") {
                                Task { await rotate(database) }
                            }
                            .tint(.orange)
                        }
                        .contextMenu {
                            Button("Rotate Password", systemImage: "key") {
                                Task { await rotate(database) }
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDelete = database
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Databases")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Database", systemImage: "plus") { showAdd = true }
            }
        }
        .refreshable { await data.load() }
        .task { await data.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .alert("Password Rotated", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .sheet(isPresented: $showAdd) {
            AddDatabaseSheet(service: service, hosts: data.value?.hosts ?? []) {
                await data.load()
            }
        }
        .confirmationDialog(
            "Delete Database?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { database in
            Button("Delete \(database.database)", role: .destructive) {
                Task { await delete(database) }
            }
        } message: { _ in
            Text("All data in this database is permanently deleted.")
        }
    }

    private func rotate(_ database: OcdDatabase) async {
        do {
            _ = try await APIClient.shared.ocdResetDatabasePassword(serviceID: service.id, databaseID: database.id)
            feedback += 1
            notice = String(localized: "The password for \(database.database) was changed. View the new password in the OCD Panel.")
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ database: OcdDatabase) async {
        do {
            try await APIClient.shared.ocdDeleteDatabase(serviceID: service.id, databaseID: database.id)
            feedback += 1
            await data.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AddDatabaseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let service: Service
    let hosts: [OcdDatabases.DatabaseHost]
    let onAdded: () async -> Void

    @State private var name = ""
    @State private var remote = "%"
    @State private var hostID: Int?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Database name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Letters, numbers and underscores, up to 48 characters.")
                }

                Section {
                    TextField("Allowed connections", text: $remote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Use % to allow any host, or an IP address, CIDR range or hostname.")
                }

                if hosts.count > 1 {
                    Section("Database Host") {
                        Picker("Host", selection: $hostID) {
                            ForEach(hosts) { host in
                                Text(host.name).tag(Optional(host.id))
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Database")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await create() } }
                            .disabled(name.trimmed.isEmpty)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium])
    }

    private func create() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.ocdCreateDatabase(
                serviceID: service.id,
                name: name.trimmed,
                remote: remote.trimmed.isEmpty ? "%" : remote.trimmed,
                hostID: hostID ?? hosts.first?.id
            )
            await onAdded()
            dismiss()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Logs

struct OcdLogsView: View {
    let service: Service

    @State private var logs: OcdLogs?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let logs {
                if logs.text.isEmpty {
                    ContentUnavailableView(
                        "No Output Yet",
                        systemImage: "text.alignleft",
                        description: Text("The container hasn't written any logs.")
                    )
                } else {
                    ScrollView {
                        Text(logs.text)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .defaultScrollAnchor(.bottom)
                    .safeAreaInset(edge: .bottom) {
                        if !logs.isLive {
                            Text("Sample output. Live logs aren't available for this container right now.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(8)
                                .frame(maxWidth: .infinity)
                                .background(.bar)
                        }
                    }
                }
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load Logs", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let logs, !logs.text.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: logs.text) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        // Refresh while the screen is visible; the task is cancelled when it goes away.
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func load() async {
        do {
            logs = try await APIClient.shared.ocdLogs(serviceID: service.id)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            if logs == nil { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}

// MARK: - Version & updates

struct OcdUpdatesView: View {
    let service: Service

    @State private var version: Resource<InstanceVersion>
    @State private var showConfirm = false
    @State private var isUpdating = false
    @State private var errorMessage: String?
    @State private var done = 0

    init(service: Service) {
        self.service = service
        let id = service.id
        _version = State(initialValue: Resource { try await APIClient.shared.ocdVersion(serviceID: id) })
    }

    var body: some View {
        ResourceView(resource: version) { info in
            List {
                Section {
                    ValueRow("Installed", info.deployed ?? String(localized: "Unknown", comment: "Status"))
                    ValueRow("Latest", info.latest ?? String(localized: "Unknown", comment: "Status"))
                    if let note = info.note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if info.updateAvailable {
                    Section {
                        Button {
                            showConfirm = true
                        } label: {
                            HStack {
                                Label("Update Now", systemImage: "arrow.down.circle")
                                Spacer()
                                if isUpdating { ProgressView() }
                            }
                        }
                        .disabled(isUpdating)
                    } footer: {
                        Text("Updating restarts the app and can cause downtime or data loss. Make a backup first.")
                    }
                } else {
                    Section {
                        Label("You're up to date", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Version & Updates")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await version.load() }
        .task { await version.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: done)
        .confirmationDialog("Update \(service.displayName)?", isPresented: $showConfirm, titleVisibility: .visible) {
            Button("I Have a Backup, Update", role: .destructive) {
                Task { await update() }
            }
        } message: {
            Text("The app restarts during the update. Downtime and, rarely, data loss are possible.")
        }
    }

    private func update() async {
        isUpdating = true
        defer { isUpdating = false }
        do {
            try await APIClient.shared.ocdUpdate(serviceID: service.id)
            done += 1
            await version.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Group

struct OcdGroupPickerView: View {
    var controller: ServiceController

    @State private var groups: Resource<[OcdGroup]>
    @State private var selection: String?
    @State private var errorMessage: String?
    @State private var changed = 0

    init(controller: ServiceController) {
        self.controller = controller
        _groups = State(initialValue: Resource { try await APIClient.shared.ocdGroups() })
    }

    var body: some View {
        ResourceView(resource: groups) { list in
            List {
                Section {
                    row(title: String(localized: "No Group"), subtitle: nil, id: nil)
                    ForEach(list) { group in
                        row(
                            title: group.name,
                            subtitle: group.targetNodeName.map { String(localized: "Runs on \($0)") },
                            id: group.id
                        )
                    }
                } footer: {
                    Text("Apps in the same group share a private network and can talk to each other.")
                }
            }
        }
        .navigationTitle("Group")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            selection = controller.service.ocdGroupId
            await groups.loadIfNeeded()
        }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: changed)
    }

    private func row(title: String, subtitle: String?, id: String?) -> some View {
        Button {
            Task { await assign(id) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if selection == id {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
    }

    private func assign(_ id: String?) async {
        guard id != selection else { return }
        do {
            try await APIClient.shared.ocdAssignGroup(serviceID: controller.service.id, groupID: id)
            selection = id
            changed += 1
            await controller.refresh()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Export

struct OcdExportView: View {
    let service: Service

    @State private var bundle: JSONValue?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Text("Generate a portable Docker Compose bundle for this app. Nothing is moved or copied: download the bundle and run its restore script on your own server.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button {
                    Task { await generate() }
                } label: {
                    HStack {
                        Label(bundle == nil ? "Generate Bundle" : "Regenerate Bundle", systemImage: "shippingbox")
                        Spacer()
                        if isWorking { ProgressView() }
                    }
                }
                .disabled(isWorking)
            }

            if let bundle {
                Section {
                    ShareLink(item: bundle.prettyPrinted) {
                        Label("Share Bundle", systemImage: "square.and.arrow.up")
                    }
                    if let compose = bundle["docker_compose_yml"].text {
                        ShareLink(item: compose) {
                            Label("Share Compose File", systemImage: "doc.plaintext")
                        }
                    }
                } footer: {
                    Text("The bundle can contain environment values and secrets. Share it only with places you trust.")
                }

                if let compose = bundle["docker_compose_yml"].text {
                    Section("docker-compose.yml") {
                        Text(compose)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Export")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
    }

    private func generate() async {
        isWorking = true
        defer { isWorking = false }
        do {
            bundle = try await APIClient.shared.ocdPortableBundle(serviceID: service.id)
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
