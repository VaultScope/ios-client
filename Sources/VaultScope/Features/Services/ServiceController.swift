import Foundation
import Observation

/// State and actions for one service's detail screen. Shared by every kind of service.
@Observable @MainActor
final class ServiceController {
    var service: Service
    var runtime: OcdRuntime?
    var busyPower: PowerAction?
    var isWorking = false
    var errorMessage: String?
    var deleted = false
    /// Incremented after each successful action, to trigger haptic feedback.
    var successCount = 0

    private var followUp: Task<Void, Never>?

    init(_ service: Service) {
        self.service = service
    }

    // MARK: Refresh

    func refresh() async {
        if let latest = try? await APIClient.shared.service(id: service.id) {
            service = latest
        }
        if service.kind.isContainer {
            await refreshRuntime()
        }
    }

    func refreshRuntime() async {
        if let latest = try? await APIClient.shared.ocdRuntime(serviceID: service.id) {
            runtime = latest
        }
    }

    /// Power and lifecycle actions are queued as jobs, so check back a few times after one.
    private func scheduleFollowUp() {
        followUp?.cancel()
        followUp = Task { [weak self] in
            for delay in [2.0, 5.0, 10.0, 20.0] {
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { return }
                await self?.refresh()
            }
        }
    }

    func stopFollowUp() {
        followUp?.cancel()
        followUp = nil
    }

    // MARK: Actions

    func power(_ action: PowerAction) async {
        busyPower = action
        defer { busyPower = nil }
        do {
            try await APIClient.shared.power(serviceID: service.id, action: action)
            successCount += 1
            scheduleFollowUp()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rename(to name: String) async {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty else { return }
        await run {
            try await APIClient.shared.rename(serviceID: self.service.id, name: trimmed)
            self.service.name = trimmed
        }
    }

    func cancel(immediately: Bool) async {
        await run {
            try await APIClient.shared.cancel(serviceID: self.service.id, immediately: immediately, reason: nil)
            await self.refresh()
        }
    }

    func uncancel() async {
        await run {
            try await APIClient.shared.uncancel(serviceID: self.service.id)
            await self.refresh()
        }
    }

    func delete() async {
        await run {
            try await APIClient.shared.delete(serviceID: self.service.id)
            self.deleted = true
        }
    }

    func reinstall(os: String) async {
        await run {
            try await APIClient.shared.reinstall(serviceID: self.service.id, os: os)
            self.scheduleFollowUp()
        }
    }

    func reinstallContainer() async {
        await run {
            try await APIClient.shared.ocdReinstall(serviceID: self.service.id)
            self.scheduleFollowUp()
        }
    }

    /// Runs an action with the shared busy flag, error alert and success feedback.
    func run(_ work: @MainActor () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
            successCount += 1
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
