import XCTest
@testable import DevDeck

/// Port-conflict flow: the proactive pre-check before launching a daemon, the reactive
/// check after a fast failure, "Kill & start" with SIGKILL escalation, and the watchdog
/// pausing instead of burning retries on an occupied port.
@MainActor
final class ProcessManagerPortConflictTests: XCTestCase {

    private static let fastPolicy = SupervisionPolicy(
        restartDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)],
        stabilityWindow: .milliseconds(150),
        adoptedPollInterval: .milliseconds(30),
        portFreePollInterval: .milliseconds(10),
        portFreeTimeout: .milliseconds(100)
    )

    private func daemon(watchdog: Bool = false) -> Command {
        Command(id: UUID(), name: "pf", command: "kubectl port-forward svc/x 8080:80",
                isDaemon: true, watchdogEnabled: watchdog, port: 8080)
    }

    private func makeManager(
        runner: FakeCommandRunner,
        inspector: FakePortInspector,
        reaper: FakeDaemonReaper? = nil
    ) -> ProcessManager {
        ProcessManager(runner: runner, notifier: FakeNotifier(), reaper: reaper ?? FakeDaemonReaper(),
                       portInspector: inspector, policy: Self.fastPolicy)
    }

    func testProactiveCheckBlocksStartWhenPortOccupied() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector)

        m.run(c)

        await sleepUntil { m.portConflicts[c.id] != nil }
        XCTAssertTrue(fake.startedCommandIDs.isEmpty, "occupied port — the daemon must not start")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertEqual(m.portConflicts[c.id]?.port, 8080)
        XCTAssertEqual(m.portConflicts[c.id]?.occupant, PortOccupant(pid: 555, processName: "python3"))
    }

    func testProactiveCheckLaunchesWhenPortFree() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector)

        m.run(c)

        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertEqual(inspector.queriedPorts, [8080], "the pre-check actually ran")
        XCTAssertNil(m.portConflicts[c.id])
    }

    func testKillAndStartFreesPortAndLaunches() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let reaper = FakeDaemonReaper()
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector, reaper: reaper)

        m.run(c)
        await sleepUntil { m.portConflicts[c.id] != nil }

        m.killOccupantAndStart(c.id)
        inspector.occupants = [:]   // SIGTERM worked — the port is free

        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertEqual(reaper.killed, [555])
        XCTAssertTrue(reaper.forceKilled.isEmpty, "no escalation when SIGTERM is enough")
        XCTAssertNil(m.portConflicts[c.id], "conflict cleared after a successful start")
    }

    func testKillAndStartEscalatesToSigkillWhenPortStaysBusy() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let reaper = FakeDaemonReaper()
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector, reaper: reaper)

        m.run(c)
        await sleepUntil { m.portConflicts[c.id] != nil }

        m.killOccupantAndStart(c.id)   // the occupant ignores SIGTERM (port stays busy)

        await sleepUntil { reaper.forceKilled == [555] }
        inspector.occupants = [:]      // SIGKILL worked
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertNil(m.portConflicts[c.id])
    }

    func testStopDuringTheKillAndStartWaitCancelsTheLaunch() async throws {
        // "Kill & start" waits for the port to free — a deferred-start window. A stop during
        // the wait must cancel the launch and take the panel down: previously the stop found
        // no target (no run, no adopted PID, no registered window), the port freed, and the
        // daemon started anyway.
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let reaper = FakeDaemonReaper()
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector, reaper: reaper)

        m.run(c)
        await sleepUntil { m.portConflicts[c.id] != nil }

        inspector.park(query: 2, forPort: 8080)   // the kill-and-start's first port poll parks
        m.killOccupantAndStart(c.id)              // its window registers synchronously
        await sleepUntil { inspector.queriedPorts.count == 2 }
        m.stop(c.id)
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertNil(m.portConflicts[c.id], "the panel goes with the stop")

        inspector.occupants = [:]                 // SIGTERM worked — the port frees
        inspector.openGate()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(fake.startedCommandIDs.isEmpty,
                      "the stop during the wait cancelled the kill-and-start launch")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertNil(m.portConflicts[c.id])
    }

    func testReactiveDetectionAfterFastFailure() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let c = daemon()
        let m = makeManager(runner: fake, inspector: inspector)

        m.run(c)   // port free at pre-check time
        await sleepUntil { fake.startedCommandIDs.count == 1 }

        inspector.occupants[8080] = PortOccupant(pid: 777, processName: "kubectl")
        fake.controller(for: c.id)!.terminate(1)   // dies before .started — "failed to start"

        await sleepUntil { m.portConflicts[c.id] != nil }
        XCTAssertEqual(m.states[c.id], .failed(code: 1), "the row stays red; the panel appears under it")
        XCTAssertEqual(m.portConflicts[c.id]?.occupant.pid, 777)
    }

    func testWatchdogPausesOnConflictInsteadOfBurningRetries() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let reaper = FakeDaemonReaper()
        let c = daemon(watchdog: true)
        let m = makeManager(runner: fake, inspector: inspector, reaper: reaper)

        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        fake.controller(for: c.id)!.terminate(1)   // died; the restart gate must hit the occupant

        await sleepUntil { m.watchdogPhases[c.id] == .pausedOnConflict }
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "no restart attempts against an occupied port")
        XCTAssertNotNil(m.portConflicts[c.id])

        m.killOccupantAndStart(c.id)
        inspector.occupants = [:]
        await sleepUntil { fake.startedCommandIDs.count == 2 }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed, "watchdog resumes after the conflict is resolved")
    }

    func testDismissConflictClearsPanelAndPausedWatchdog() async {
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        let c = daemon(watchdog: true)
        let m = makeManager(runner: fake, inspector: inspector)

        m.run(c)
        await sleepUntil { m.portConflicts[c.id] != nil }

        m.dismissPortConflict(c.id)
        XCTAssertNil(m.portConflicts[c.id])
        XCTAssertNil(m.watchdogPhases[c.id], "paused watchdog is cleared until the next manual start")
        XCTAssertTrue(fake.startedCommandIDs.isEmpty)
    }

    func testFailedKillAndStartWaitReschedulesTheWatchdog() async {
        // "Kill & start" whose wait cannot free the port: the panel comes back, and an armed
        // watchdog must resume supervising — a scheduled restart, not an inert armed phase
        // behind the panel. The budget here is ONE attempt and the original death spent it:
        // the reschedule keeps the counter, so it gives up at once — proving both that the
        // reschedule fired and that the counter was not reset (a reset would schedule
        // attempt 1 and keep retrying behind the panel).
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let reaper = FakeDaemonReaper()
        let notifier = FakeNotifier()
        var c = daemon(watchdog: true)
        c.maxWatchdogRestarts = 1
        let m = ProcessManager(runner: fake, notifier: notifier, reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.run(c)                                   // query 1 = the first run's pre-check (free)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        fake.controller(for: c.id)!.terminate(1)   // death → attempt 1 scheduled (budget spent)
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }

        m.run(c)                                   // manual start → pre-check sees the occupant → panel
        await sleepUntil { m.portConflicts[c.id] != nil }
        m.killOccupantAndStart(c.id)               // the occupant ignores everything

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(reaper.forceKilled, [555], "the wait escalated to SIGKILL before failing")
        XCTAssertNotNil(m.portConflicts[c.id], "the panel survives the failed wait")
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "nothing launched against the occupied port")
        XCTAssertEqual(notifier.posted.filter { $0 == .watchdogGaveUp(name: "pf") }.count, 1)
    }
}
