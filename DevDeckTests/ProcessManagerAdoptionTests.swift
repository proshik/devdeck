import XCTest
@testable import DevDeck

@MainActor
final class ProcessManagerAdoptionTests: XCTestCase {

    private func daemon(id: UUID = UUID(), name: String = "pf") -> Command {
        Command(id: id, name: name, command: "kubectl port-forward svc/foo 30090:8080", isDaemon: true)
    }

    /// Millisecond port-free timeouts — the legacy-restart kill-and-wait runs in real time.
    private static let fastPolicy = SupervisionPolicy(
        restartDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)],
        stabilityWindow: .milliseconds(150),
        adoptedPollInterval: .milliseconds(30),
        portFreePollInterval: .milliseconds(10),
        portFreeTimeout: .milliseconds(100)
    )

    // MARK: adoption on startup (finding an orphaned process by command string)

    func testAdoptsSurvivingOrphan() {
        let reaper = FakeDaemonReaper()
        let notifier = FakeNotifier()
        let c = daemon()
        reaper.orphanByCommand[c.command] = 9001
        let m = ProcessManager(runner: FakeCommandRunner(), notifier: notifier, reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertEqual(m.states[c.id], .daemonRunning)
        XCTAssertTrue(m.hasLiveDaemons())
        XCTAssertEqual(m.aliveDaemons, [c.id])
        XCTAssertEqual(notifier.posted, [.daemonAdopted(name: "pf")])
    }

    func testNoOrphanNothingAdopted() {
        let reaper = FakeDaemonReaper()   // orphanByCommand is empty → no orphans
        let notifier = FakeNotifier()
        let c = daemon()
        let m = ProcessManager(runner: FakeCommandRunner(), notifier: notifier, reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertNil(m.states[c.id])
        XCTAssertFalse(m.hasLiveDaemons())
        XCTAssertTrue(notifier.posted.isEmpty)
    }

    func testNonDaemonCommandsIgnored() {
        let reaper = FakeDaemonReaper()
        let c = Command(id: UUID(), name: "build", command: "just build", isDaemon: false)
        reaper.orphanByCommand[c.command] = 9001   // even if matched — it's not a daemon
        let m = ProcessManager(runner: FakeCommandRunner(), reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertNil(m.states[c.id])
    }

    // MARK: adoption via the pre-migration command string

    private func migratedTunnel() -> Command {
        var c = Command(id: UUID(), name: "Tunnel vds",
                        command: "ssh -N -D 127.0.0.1:1080 -o ServerAliveInterval=15 root@host",
                        isDaemon: true, watchdogEnabled: true, port: 1080)
        c.legacyCommandString = "ssh -N -D 127.0.0.1:1080 root@host"
        return c
    }

    func testLegacyMatchRestartsOnceWithTheMigratedCommand() async throws {
        // The survivor predates the migration: adopting it as-is would keep it on the old,
        // keepalive-less line. It is killed and the migrated command started in its place.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let notifier = FakeNotifier()
        let c = migratedTunnel()
        reaper.orphanByCommand[c.legacyCommandString!] = 9001   // only the legacy string matches
        // Fake inspector (port free) + fast policy: the kill-and-wait must never touch real lsof.
        let m = ProcessManager(runner: fake, notifier: notifier, reaper: reaper,
                               portInspector: FakePortInspector(), policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertEqual(reaper.killed, [9001], "the pre-update survivor is killed")
        XCTAssertEqual(reaper.probedCommands, [c.command, c.legacyCommandString!],
                       "current string first, legacy second")
        XCTAssertTrue(notifier.posted.isEmpty, "no adoption banner — the log tells the story")

        await sleepUntil { fake.startedCommandIDs.count == 1 }
        let started = try XCTUnwrap(fake.controller(for: c.id), "the migrated command was started")
        XCTAssertEqual(started.command.command, c.command,
                       "the MIGRATED line is launched, never the legacy one")
        XCTAssertEqual(started.command.legacyCommandString, c.legacyCommandString)

        started.started(pid: 42)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed,
                       "the watchdog arms via the persisted flag, as with any start")
    }

    func testLegacyRestartWithStuckPortSurfacesTheConflictPanel() async throws {
        // The survivor ignores SIGTERM: after the kill-and-wait window the migrated command
        // starts anyway, fails on the occupied port, and the EXISTING reactive check raises
        // the conflict panel — no new machinery.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let inspector = FakePortInspector()
        inspector.occupants[1080] = PortOccupant(pid: 9001, processName: "ssh")   // never frees
        var c = migratedTunnel()
        c.watchdogEnabled = false   // the panel must come from the reactive check, not the watchdog
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertEqual(reaper.forceKilled, [9001], "SIGKILL escalation ran")
        try XCTUnwrap(fake.controller(for: c.id)).terminate(1)   // bind fails on the occupied port
        await sleepUntil { m.portConflicts[c.id] != nil }
        XCTAssertEqual(m.portConflicts[c.id]?.occupant.pid, 9001)
    }

    func testLegacyStringNotProbedWhenCurrentCommandMatches() {
        let reaper = FakeDaemonReaper()
        var c = daemon()
        c.legacyCommandString = "kubectl port-forward OLD"
        reaper.orphanByCommand[c.command] = 9001
        let m = ProcessManager(runner: FakeCommandRunner(), reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertEqual(m.states[c.id], .daemonRunning)
        XCTAssertEqual(reaper.probedCommands, [c.command],
                       "the legacy probe only runs when the current string finds nothing")
        XCTAssertTrue(reaper.killed.isEmpty, "a current-string match adopts without a restart")
    }

    func testCommandWithoutLegacyStringProbesOnlyItsOwnCommand() {
        let reaper = FakeDaemonReaper()   // no orphans at all
        let c = daemon()                  // no legacyCommandString
        let m = ProcessManager(runner: FakeCommandRunner(), reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertNil(m.states[c.id])
        XCTAssertEqual(reaper.probedCommands, [c.command], "unchanged behavior — a single probe")
    }

    // MARK: stopping an adopted daemon

    func testStopAdoptedDaemonKillsTreeAndFreesState() {
        let reaper = FakeDaemonReaper()
        let c = daemon()
        reaper.orphanByCommand[c.command] = 9001
        let m = ProcessManager(runner: FakeCommandRunner(), reaper: reaper)
        m.adoptSurvivingDaemons(commands: [c.id: c])

        m.stop(c.id)

        XCTAssertEqual(reaper.killed, [9001], "stopping an adopted daemon kills the PID subtree")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertFalse(m.hasLiveDaemons())
    }

    func testRerunOverAdoptedKillsOldFirst() async {
        // Re-running (e.g. a chain step) on top of an adopted daemon kills the old
        // process; subsequent control goes through the new run (not by PID).
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let c = daemon()
        reaper.orphanByCommand[c.command] = 9001
        let m = ProcessManager(runner: fake, reaper: reaper)
        m.adoptSurvivingDaemons(commands: [c.id: c])
        XCTAssertEqual(m.states[c.id], .daemonRunning)

        m.run(c)
        XCTAssertEqual(reaper.killed, [9001], "adopted process is killed before starting a new run")

        let ctrl = try! XCTUnwrap(fake.controller(for: c.id))
        ctrl.started(pid: 5555)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        m.stop(c.id)   // stop now goes through the handle normally, not by the old PID
        await yieldUntil { m.states[c.id] == .idle }

        XCTAssertEqual(reaper.killed, [9001], "reaper is not called again — the new run stops normally")
        XCTAssertEqual(ctrl.stopCount, 1)
    }

    func testAdoptedDaemonCountsForExitDialog() {
        // An adopted daemon must be counted by the quit dialog (aliveDaemons).
        let reaper = FakeDaemonReaper()
        let c = daemon()
        reaper.orphanByCommand[c.command] = 9001
        let m = ProcessManager(runner: FakeCommandRunner(), reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        XCTAssertTrue(m.hasLiveDaemons())
        XCTAssertEqual(m.aliveDaemons, [c.id])
    }
}
