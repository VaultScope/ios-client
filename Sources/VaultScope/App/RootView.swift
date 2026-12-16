import SwiftUI

@main
struct VaultScopeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Color.brand)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch app.phase {
            case .launching:
                ProgressView()
            case .signedOut:
                LoginView()
            case .signedIn:
                MainTabs()
            }

            // Hides content in the app switcher and until the user authenticates.
            if app.phase == .signedIn, app.isLocked || (app.appLockEnabled && scenePhase != .active) {
                LockView()
                    .transition(.opacity)
            }
        }
        .animation(.default, value: app.phase)
        .task { await app.start() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background { app.lockIfNeeded() }
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 24) {
            VaultMark(height: 56)
            Text("VaultScope is Locked")
                .font(.title2.weight(.semibold))
            if app.isLocked {
                Button {
                    Task { await app.unlock() }
                } label: {
                    Label("Unlock with \(BiometricAuth.methodName)", systemImage: "lock.open")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .avoidingFold()
        .background(.background)
        .task(id: scenePhase) {
            if scenePhase == .active { await app.unlock() }
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house") {
                HomeView()
            }
            Tab("Services", systemImage: "server.rack") {
                ServicesView()
            }
            Tab("Support", systemImage: "lifepreserver") {
                SupportView()
            }
            Tab("Account", systemImage: "person.crop.circle") {
                AccountView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
