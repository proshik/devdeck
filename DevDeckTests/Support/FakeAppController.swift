import Foundation
@testable import DevDeck

/// Scriptable `AppController` for orchestration tests — no real application shutdown.
@MainActor
final class FakeAppController: AppController {
    var apps: [RunningApp] = []
    /// Bundle IDs that will "close" on quit; the rest "stay alive".
    var willQuit: Set<String> = []

    private(set) var quitCalls: [[String]] = []
    private(set) var relaunchCalls: [[String]] = []

    /// Test hook: when armed, the next `quit` suspends until `releaseQuit()` — a stop can land
    /// inside the app-quit window. Suspends without blocking the main actor.
    private var quitGateArmed = false
    private var quitGate: CheckedContinuation<Void, Never>?

    func gateNextQuit() { quitGateArmed = true }

    func releaseQuit() {
        guard let continuation = quitGate else { return }
        quitGate = nil
        continuation.resume()
    }

    func runningApps() -> [RunningApp] { apps }

    func quit(_ bundleIDs: [String], timeout: TimeInterval) async -> [String] {
        quitCalls.append(bundleIDs)
        if quitGateArmed {
            quitGateArmed = false
            await withCheckedContinuation { quitGate = $0 }
        }
        return bundleIDs.filter { willQuit.contains($0) }
    }

    func relaunch(_ bundleIDs: [String]) {
        relaunchCalls.append(bundleIDs)
    }
}
