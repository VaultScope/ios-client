import SwiftUI

private struct EnvRow: Identifiable, Equatable {
    let id = UUID()
    var key: String
    var value: String

    var isSensitive: Bool {
        let upper = key.uppercased()
        return ["PASSWORD", "SECRET", "TOKEN", "KEY", "PASS"].contains { upper.contains($0) }
    }
}

struct OcdEnvironmentView: View {
    var controller: ServiceController

    @State private var rows: [EnvRow] = []
    @State private var original: [String: String] = [:]
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var saved = 0

    private var current: [String: String] {
        var result: [String: String] = [:]
        for row in rows where !row.key.trimmed.isEmpty { result[row.key.trimmed] = row.value }
        return result
    }

    private var isDirty: Bool { current != original }

    var body: some View {
        List {
            Section {
                ForEach($rows) { $row in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("NAME", text: $row.key)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        if row.isSensitive {
                            SecureField("Value", text: $row.value)
                        } else {
                            TextField("Value", text: $row.value)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { rows.remove(atOffsets: $0) }

                Button("Add Variable", systemImage: "plus") {
                    rows.append(EnvRow(key: "", value: ""))
                }
            } footer: {
                Text("Restart the container after saving for changes to take effect.")
            }
        }
        .navigationTitle("Environment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(!isDirty)
                }
            }
        }
        .onAppear(perform: load)
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: saved)
    }

    private func load() {
        guard rows.isEmpty else { return }
        let env = controller.service.environment
        rows = env.map { EnvRow(key: $0.key, value: $0.value) }
        original = Dictionary(env.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let values = current
        do {
            try await APIClient.shared.ocdUpdateEnvironment(
                serviceID: controller.service.id,
                env: values,
                templateSlug: controller.service.ocdTemplateSlug,
                composeYAML: controller.service.customComposeYAML
            )
            original = values
            saved += 1
            await controller.refresh()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct OcdComposeView: View {
    var controller: ServiceController

    @State private var text = ""
    @State private var original = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var saved = 0

    private var isDirty: Bool { text != original }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else {
                TextEditor(text: $text)
                    .font(.footnote.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal)
            }
        }
        .navigationTitle("Compose File")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(!isDirty || isLoading)
                }
            }
        }
        .task { await load() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: saved)
    }

    private func load() async {
        defer { isLoading = false }
        if let existing = controller.service.customComposeYAML {
            text = existing
            original = existing
            return
        }
        do {
            let bundle = try await APIClient.shared.ocdExport(serviceID: controller.service.id)
            let yaml = bundle["docker_compose_yml"].text ?? ""
            text = yaml
            original = yaml
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let env = Dictionary(
            controller.service.environment.map { ($0.key, $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        do {
            try await APIClient.shared.ocdUpdateEnvironment(
                serviceID: controller.service.id,
                env: env,
                templateSlug: controller.service.ocdTemplateSlug,
                composeYAML: text
            )
            original = text
            saved += 1
            await controller.refresh()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
