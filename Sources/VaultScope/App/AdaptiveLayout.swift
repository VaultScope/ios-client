import SwiftUI

// MARK: - Fold detection (iPhone Duo and other foldables)

/// The fold of a foldable device inside a view, in that view's coordinate space.
struct Fold: Equatable {
    /// `.vertical` when the crease runs top to bottom and splits the view into leading and trailing panes.
    var axis: Axis
    /// The fold, including the margins the system asks interactive content to keep clear of.
    var frame: CGRect
}

enum FoldDetection {
    /// The active division (fold) that splits the proxy's view, if any. Always `nil` before iOS 27.1.
    @MainActor
    static func fold(in proxy: GeometryProxy) -> Fold? {
        guard #available(iOS 27.1, macOS 27.1, *) else { return nil }
        let size = proxy.size
        for region in proxy.reservedRegions(kind: .division) where region.isActive {
            let frame = region.frame
            if frame.height >= frame.width, frame.minX > 0, frame.maxX < size.width {
                return Fold(axis: .vertical, frame: frame)
            }
            if frame.width > frame.height, frame.minY > 0, frame.maxY < size.height {
                return Fold(axis: .horizontal, frame: frame)
            }
        }
        return nil
    }
}

/// Fills the available space and hands its content the fold that crosses it, if any.
struct FoldReader<Content: View>: View {
    @ViewBuilder let content: (Fold?) -> Content

    var body: some View {
        GeometryReader { proxy in
            content(FoldDetection.fold(in: proxy))
        }
    }
}

// MARK: - Adaptive split navigation

extension EnvironmentValues {
    /// Whether the surrounding split view shows its list and detail side by side.
    @Entry var isSplitExpanded = false
}

/// List-detail navigation for every screen size.
///
/// - Compact width (iPhone, a folded foldable, narrow multitasking windows): a single navigation stack.
/// - Regular width (iPad, wide windows): list and detail side by side.
/// - An open foldable with a vertical fold: always side by side, with the column boundary on the fold and
///   both columns' content kept clear of it, so nothing sits on the crease.
struct AdaptiveSplitView<Sidebar: View, Detail: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var visibility: NavigationSplitViewVisibility = .all

    private let sidebar: Sidebar
    private let detail: Detail

    init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.detail = detail()
    }

    var body: some View {
        FoldReader { fold in
            let crease = fold?.axis == .vertical ? fold : nil
            let clearance = (crease?.frame.width ?? 0) / 2
            let expanded = crease != nil || sizeClass == .regular

            NavigationSplitView(columnVisibility: $visibility) {
                sidebar
                    .safeAreaPadding(.trailing, clearance)
                    .navigationSplitViewColumnWidth(
                        min: crease?.frame.midX ?? 280,
                        ideal: crease?.frame.midX ?? 340,
                        max: crease?.frame.midX ?? 420
                    )
                    .environment(\.isSplitExpanded, expanded)
                    .environment(\.horizontalSizeClass, crease != nil ? .compact : sizeClass)
            } detail: {
                detail
                    .safeAreaPadding(.leading, clearance)
                    .environment(\.isSplitExpanded, expanded)
                    .environment(\.horizontalSizeClass, crease != nil ? .compact : sizeClass)
            }
            .navigationSplitViewStyle(.balanced)
            // Each side of an open fold is a phone-sized pane, so show both columns instead of one stretched stack.
            .environment(\.horizontalSizeClass, crease != nil ? .regular : sizeClass)
        }
    }
}

/// Selects `value` when the split view shows list and detail side by side and nothing is selected yet,
/// so the detail column isn't empty. Does nothing on compact widths, where selecting would push a screen.
struct DefaultSplitSelection<Value: Hashable>: ViewModifier {
    @Environment(\.isSplitExpanded) private var isExpanded
    @Binding var selection: Value?
    let value: Value

    func body(content: Content) -> some View {
        content
            .onAppear(perform: apply)
            .onChange(of: isExpanded) { _, _ in apply() }
    }

    private func apply() {
        if isExpanded, selection == nil { selection = value }
    }
}

// MARK: - Single-pane screens

extension View {
    /// Keeps self-contained content (a lock screen, a sign-in form) on one side of an open fold
    /// instead of centring it across the crease.
    func avoidingFold() -> some View {
        modifier(FoldAvoidingModifier())
    }

    /// Limits a grouped form to a comfortable reading width on wide screens, keeping the grouped background edge to edge.
    func readableFormWidth(_ maxWidth: CGFloat = 560) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}

private struct FoldAvoidingModifier: ViewModifier {
    func body(content: Content) -> some View {
        FoldReader { fold in
            switch fold?.axis {
            case .vertical:
                content
                    .frame(width: fold?.frame.minX)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .horizontal:
                content
                    .frame(height: fold?.frame.minY)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case nil:
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Service removal

/// Lets a service screen tell the list that owns it that the service is gone.
/// In a split view `dismiss()` can't close the detail column, so the owner clears its selection instead.
struct ServiceRemovedAction: Sendable {
    let handler: @MainActor @Sendable (String) -> Void

    @MainActor
    func callAsFunction(_ serviceID: String) {
        handler(serviceID)
    }
}

extension EnvironmentValues {
    @Entry var serviceRemoved = ServiceRemovedAction { _ in }
}
