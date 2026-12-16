import SwiftUI

/// Loads one value from the API and tracks its state for a screen.
/// Keeps showing the previous value while refreshing, so pull-to-refresh never blanks the screen.
@Observable @MainActor
final class Resource<Value: Sendable> {
    private(set) var value: Value?
    private(set) var errorMessage: String?
    private(set) var isLoading = false

    private let fetch: @Sendable () async throws -> Value

    init(_ fetch: @escaping @Sendable () async throws -> Value) {
        self.fetch = fetch
    }

    var hasLoaded: Bool { value != nil }

    /// Loads if nothing has been loaded yet.
    func loadIfNeeded() async {
        guard value == nil, !isLoading else { return }
        await load()
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            value = try await fetch()
            errorMessage = nil
        } catch is CancellationError {
            // The screen went away or a refresh was superseded.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Replaces the value locally (after an edit the server already confirmed).
    func set(_ newValue: Value) {
        value = newValue
        errorMessage = nil
    }
}

/// Shows a loading indicator, an error with retry, or the content once loaded.
struct ResourceView<Value: Sendable, Content: View>: View {
    let resource: Resource<Value>
    @ViewBuilder var content: (Value) -> Content

    var body: some View {
        if let value = resource.value {
            content(value)
        } else if let message = resource.errorMessage {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await resource.load() } }
                    .buttonStyle(.bordered)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Error alert

private struct ErrorAlert: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content.alert(
            "Something Went Wrong",
            isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        modifier(ErrorAlert(message: message))
    }
}
