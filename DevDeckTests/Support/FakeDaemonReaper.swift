import Foundation
@testable import DevDeck

/// Fake reaper: programmable orphans per command and a kill log — no real processes.
@MainActor
final class FakeDaemonReaper: DaemonReaper {
    /// Command → PID of the found orphan. No key → orphan not found.
    var orphanByCommand: [String: Int32] = [:]
    /// PIDs considered alive by `isAlive` (the adopted-daemon watchdog poll).
    var alivePIDs: Set<Int32> = []
    private(set) var killed: [Int32] = []
    private(set) var forceKilled: [Int32] = []
    /// Every needle ever probed, in order — asserts WHICH strings adoption searched by.
    private(set) var probedCommands: [String] = []

    func findOrphan(matchingCommand command: String) -> Int32? {
        probedCommands.append(command)
        return orphanByCommand[command]
    }

    func killTree(pid: Int32) { killed.append(pid) }
    func forceKillTree(pid: Int32) { forceKilled.append(pid) }
    func isAlive(pid: Int32) -> Bool { alivePIDs.contains(pid) }
}
