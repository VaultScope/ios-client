import SwiftUI
import UIKit

extension Color {
    /// The VaultScope violet. Lightened in dark mode to keep contrast.
    static let brand = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.48, blue: 1.0, alpha: 1)
            : UIColor(red: 82 / 255, green: 1 / 255, blue: 245 / 255, alpha: 1)
    })
}

/// The VaultScope "V" mark, tinted with the brand colour.
struct VaultMark: View {
    var height: CGFloat = 48

    var body: some View {
        Image("VaultMark", bundle: .module)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .foregroundStyle(Color.brand)
            .accessibilityHidden(true)
    }
}

enum Tone {
    case good, warning, bad, neutral

    var color: Color {
        switch self {
        case .good: return .green
        case .warning: return .orange
        case .bad: return .red
        case .neutral: return .secondary
        }
    }
}

/// A status as a coloured dot plus text. The text always carries the meaning, the colour only reinforces it.
struct StatusLabel: View {
    let title: String
    let tone: Tone

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tone.color)
                .frame(width: 8, height: 8)
            Text(title)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Service {
    var tone: Tone {
        if cancelAtPeriodEnd, !isTerminated { return .warning }
        switch status {
        case "running", "active": return .good
        case "suspended": return .warning
        case "terminated": return .bad
        default: return .neutral
        }
    }
}

extension Ticket {
    var tone: Tone {
        switch status {
        case "waiting_customer": return .warning
        case "in_progress": return .good
        case "closed": return .neutral
        default: return .good
        }
    }
}

extension Invoice {
    var tone: Tone {
        switch status {
        case "paid": return .good
        case "overdue": return .bad
        case "pending": return .warning
        default: return .neutral
        }
    }
}

/// A row that shows a label and a value, selectable for copying.
/// A literal label is localized (like `Text`); a `String` label is shown as is.
struct ValueRow: View {
    let label: Text
    let value: String
    var monospaced = false

    init(_ label: LocalizedStringKey, _ value: String, monospaced: Bool = false) {
        self.label = Text(label)
        self.value = value
        self.monospaced = monospaced
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ label: S, _ value: String, monospaced: Bool = false) {
        self.label = Text(label)
        self.value = value
        self.monospaced = monospaced
    }

    var body: some View {
        LabeledContent {
            Text(value)
                .font(monospaced ? .body.monospaced() : .body)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        } label: {
            label
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = value
            }
        }
    }
}

/// Shows an image behind the API's authentication (ticket attachments).
struct AuthenticatedImage: View {
    let url: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                Label("Image unavailable", systemImage: "photo")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            guard image == nil else { return }
            do {
                let data = try await APIClient.shared.attachmentData(url: url)
                if let decoded = UIImage(data: data) { image = decoded } else { failed = true }
            } catch is CancellationError {
            } catch {
                failed = true
            }
        }
    }
}
