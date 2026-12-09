import Foundation
@testable import DevDeck

/// Programmable port table — no real lsof. Thread-safe: `occupant(ofPort:)` is called
/// from a detached task while tests mutate `occupants` on the main actor.
final class FakePortInspector: PortInspector, @unchecked Sendable {
    private let lock = NSLock()
    private var _occupants: [Int: PortOccupant] = [:]
    private var _queriedPorts: [Int] = []
    /// Test hook: park the Nth (1-based) query for `port` until `openGate()` — a stop can land
    /// inside that query's window (the proactive pre-check's lsof).
    private var _park: (port: Int, query: Int)?
    private var _gate: DispatchSemaphore?

    var occupants: [Int: PortOccupant] {
        get { lock.lock(); defer { lock.unlock() }; return _occupants }
        set { lock.lock(); defer { lock.unlock() }; _occupants = newValue }
    }
    /// Query log — asserts that the pre-check actually ran.
    var queriedPorts: [Int] { lock.lock(); defer { lock.unlock() }; return _queriedPorts }

    /// Arm the gate: the `query`-th (1-based) call for `port` blocks until `openGate()`.
    func park(query: Int, forPort port: Int) {
        lock.lock(); _park = (port, query); _gate = DispatchSemaphore(value: 0); lock.unlock()
    }

    /// Release the parked query (if any).
    func openGate() {
        lock.lock(); let gate = _gate; _gate = nil; _park = nil; lock.unlock()
        gate?.signal()
    }

    func occupant(ofPort port: Int) -> PortOccupant? {
        lock.lock()
        _queriedPorts.append(port)
        let park = _park
        let gate = _gate
        let queryNumber = _queriedPorts.filter { $0 == port }.count
        lock.unlock()
        if let park, let gate, park.port == port, park.query == queryNumber {
            _ = gate.wait(timeout: .now() + 10)   // the test opens it; the timeout only bounds a failed test
        }
        lock.lock(); defer { lock.unlock() }
        return _occupants[port]
    }
}
