import SwiftUI

// MARK: - Groups

struct OcdGroupsView: View {
    @State private var groups: Resource<[OcdGroup]>
    @State private var showCreate = false
    @State private var errorMessage: String?
    @State private var pendingDelete: OcdGroup?
    @State private var feedback = 0

    init() {
        _groups = State(initialValue: Resource { try await APIClient.shared.ocdGroups() })
    }

    var body: some View {
        ResourceView(resource: groups) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView(
                        "No Groups",
                        systemImage: "square.stack.3d.up",
                        description: Text("Groups let apps share a private network and be controlled together.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(list) { group in
                        NavigationLink {
                            OcdGroupDetailView(group: group) { await groups.load() }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name)
                                Text(subtitle(group))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDelete = group
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Groups")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Group", systemImage: "plus") { showCreate = true }
            }
        }
        .refreshable { await groups.load() }
        .task { await groups.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .sheet(isPresented: $showCreate) {
            CreateGroupSheet { await groups.load() }
        }
        .confirmationDialog(
            "Delete Group?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { group in
            Button("Delete \(group.name)", role: .destructive) {
                Task { await delete(group) }
            }
        } message: { _ in
            Text("Apps in the group keep running but are removed from it.")
        }
    }

    private func subtitle(_ group: OcdGroup) -> String {
        let count = group.serviceIds.count
        let apps = count == 1 ? String(localized: "1 app") : String(localized: "\(count) apps")
        if let node = group.targetNodeName { return "\(apps) · \(node)" }
        return apps
    }

    private func delete(_ group: OcdGroup) async {
        do {
            try await APIClient.shared.ocdDeleteGroup(id: group.id)
            feedback += 1
            await groups.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CreateGroupSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreated: () async -> Void

    @State private var name = ""
    @State private var details = ""
    @State private var nodeID: String?
    @State private var nodes: [OcdNode] = []
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description (optional)", text: $details)
                }

                if !nodes.isEmpty {
                    Section {
                        Picker("Run On", selection: $nodeID) {
                            Text("VaultScope").tag(String?.none)
                            ForEach(nodes) { node in
                                Text(node.name).tag(Optional(node.id))
                            }
                        }
                    } footer: {
                        Text("Choose one of your own servers, or leave it on VaultScope hosting.")
                    }
                }
            }
            .navigationTitle("New Group")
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
            .task { nodes = (try? await APIClient.shared.ocdNodes()) ?? [] }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium])
    }

    private func create() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.ocdCreateGroup(name: name.trimmed, description: details.trimmed, nodeID: nodeID)
            await onCreated()
            dismiss()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct OcdGroupDetailView: View {
    let group: OcdGroup
    let onChange: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var busy: PowerAction?
    @State private var errorMessage: String?
    @State private var feedback = 0
    @State private var showRename = false
    @State private var nameText = ""
    @State private var displayName: String

    init(group: OcdGroup, onChange: @escaping () async -> Void) {
        self.group = group
        self.onChange = onChange
        _displayName = State(initialValue: group.name)
    }

    var body: some View {
        List {
            Section {
                ValueRow("Name", displayName)
                if !group.description.isEmpty { ValueRow("Description", group.description) }
                ValueRow("Apps", String(group.serviceIds.count))
                if let node = group.targetNodeName { ValueRow("Runs On", node) }
            }

            PowerSection(
                canStart: !group.serviceIds.isEmpty,
                canStop: !group.serviceIds.isEmpty,
                busy: busy
            ) { action in
                Task { await run(action) }
            }

            Section {
                Button("Rename", systemImage: "pencil") {
                    nameText = displayName
                    showRename = true
                }
            }
        }
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .alert("Rename Group", isPresented: $showRename) {
            TextField("Name", text: $nameText)
            Button("Save") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func run(_ action: PowerAction) async {
        busy = action
        defer { busy = nil }
        do {
            try await APIClient.shared.ocdGroupAction(id: group.id, action: action)
            feedback += 1
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func rename() async {
        let name = nameText.trimmed
        guard !name.isEmpty else { return }
        do {
            try await APIClient.shared.ocdUpdateGroup(id: group.id, name: name, description: group.description)
            displayName = name
            feedback += 1
            await onChange()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Nodes

struct OcdNodesView: View {
    @State private var nodes: Resource<[OcdNode]>
    @State private var showAdd = false
    @State private var errorMessage: String?
    @State private var workingID: String?
    @State private var pendingDelete: OcdNode?
    @State private var feedback = 0

    init() {
        _nodes = State(initialValue: Resource { try await APIClient.shared.ocdNodes() })
    }

    var body: some View {
        ResourceView(resource: nodes) { list in
            List {
                if list.isEmpty {
                    ContentUnavailableView(
                        "No Nodes",
                        systemImage: "point.3.connected.trianglepath.dotted",
                        description: Text("Connect your own server over SSH to run apps on it.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(list) { node in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(node.name)
                                    Spacer()
                                    if workingID == node.id { ProgressView() }
                                }
                                HStack(spacing: 6) {
                                    StatusLabel(title: node.status.displayText, tone: node.isVerified ? .good : .warning)
                                    Text("· \(node.hostIP):\(node.sshPort)")
                                }
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                if let docker = node.dockerVersion {
                                    Text("Docker \(docker)")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    pendingDelete = node
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button("Verify", systemImage: "checkmark.seal") {
                                    Task { await verify(node) }
                                }
                                .tint(.green)
                            }
                            .contextMenu {
                                Button("Verify Connection", systemImage: "checkmark.seal") {
                                    Task { await verify(node) }
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    pendingDelete = node
                                }
                            }
                        }
                    } footer: {
                        Text("Swipe right on a node to verify the SSH connection and Docker.")
                    }
                }
            }
        }
        .navigationTitle("Nodes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Node", systemImage: "plus") { showAdd = true }
            }
        }
        .refreshable { await nodes.load() }
        .task { await nodes.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .sheet(isPresented: $showAdd) {
            AddNodeSheet { await nodes.load() }
        }
        .confirmationDialog(
            "Remove Node?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { node in
            Button("Remove \(node.name)", role: .destructive) {
                Task { await delete(node) }
            }
        } message: { _ in
            Text("VaultScope forgets this server's connection details. Nothing is deleted on the server itself.")
        }
    }

    private func verify(_ node: OcdNode) async {
        workingID = node.id
        defer { workingID = nil }
        do {
            try await APIClient.shared.ocdVerifyNode(id: node.id)
            feedback += 1
            await nodes.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ node: OcdNode) async {
        do {
            try await APIClient.shared.ocdDeleteNode(id: node.id)
            feedback += 1
            await nodes.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AddNodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdded: () async -> Void

    @State private var name = ""
    @State private var host = ""
    @State private var port = "22"
    @State private var user = "root"
    @State private var key = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var canAdd: Bool {
        !name.trimmed.isEmpty && !host.trimmed.isEmpty && !user.trimmed.isEmpty
            && !key.trimmed.isEmpty && Int(port.trimmed) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Host or IP address", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("SSH port", text: $port)
                        .keyboardType(.numberPad)
                    TextField("SSH user", text: $user)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    TextEditor(text: $key)
                        .font(.footnote.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 140)
                } header: {
                    Text("Private Key")
                } footer: {
                    Text("Paste an OpenSSH private key for a user that can run Docker. It's stored encrypted and used only to manage this node.")
                }
            }
            .navigationTitle("Add Node")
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
    }

    private func add() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await APIClient.shared.ocdCreateNode(
                name: name.trimmed,
                host: host.trimmed,
                port: Int(port.trimmed) ?? 22,
                user: user.trimmed,
                privateKey: key
            )
            await onAdded()
            dismiss()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
