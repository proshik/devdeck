import XCTest
@testable import DevDeck

/// Daemon watchdog: automatic restart after an unexpected death, retry limit,
/// counter reset after a stable run, adopted-daemon polling. Millisecond policy —
/// tests run in real time but fast; waits go through `sleepUntil` (Task.sleep paths).
@MainActor
final class ProcessManagerWatchdogTests: XCTestCase {

    private static let fastPolicy = SupervisionPolicy(
        restartDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)],
        stabilityWindow: .milliseconds(150),
        adoptedPollInterval: .milliseconds(30),
        portFreePollInterval: .milliseconds(10),
        portFreeTimeout: .milliseconds(100)
    )

    private func daemon(name: String = "pf", watchdog: Bool = true, port: Int? = nil) -> Command {
        Command(id: UUID(), name: name, command: "kubectl port-forward svc/x 8080:80",
                isDaemon: true, watchdogEnabled: watchdog, port: port)
    }

    private func makeManager(
        runner: FakeCommandRunner,
        notifier: FakeNotifier? = nil,
        reaper: FakeDaemonReaper? = nil,
        policy: SupervisionPolicy = ProcessManagerWatchdogTests.fastPolicy
    ) -> ProcessManager {
        ProcessManager(runner: runner, notifier: notifier ?? FakeNotifier(), reaper: reaper ?? FakeDaemonReaper(),
                       portInspector: FakePortInspector(), policy: policy)
    }

    func testUnexpectedDeathRestartsWithoutStoppedBanner() async {
        let fake = FakeCommandRunner()
        let notifier = FakeNotifier()
        let c = daemon()
        let m = makeManager(runner: fake, notifier: notifier)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)

        fake.controller(for: c.id)!.terminate(1)   // died on its own
        await sleepUntil { fake.startedCommandIDs.count == 2 }
        fake.controller(for: c.id)!.started(pid: 2)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        XCTAssertFalse(notifier.posted.contains(.daemonStopped(name: "pf", code: 1)),
                       "a scheduled restart replaces the 'daemon stopped' banner")
    }

    func testCleanExitAlsoRestarts() async {
        // A port-forward exiting 0 is still dead — the watchdog restarts regardless of code.
        let fake = FakeCommandRunner()
        let c = daemon()
        let m = makeManager(runner: fake)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        fake.controller(for: c.id)!.terminate(0)

        await sleepUntil { fake.startedCommandIDs.count == 2 }
    }

    func testUserStopDoesNotRestart() async {
        let fake = FakeCommandRunner()   // stop() auto-terminates with 143
        let c = daemon()
        let m = makeManager(runner: fake)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        m.stop(c.id)
        await yieldUntil { m.states[c.id] == .idle }
        XCTAssertNil(m.watchdogPhases[c.id], "manual stop deactivates the watchdog")

        try? await Task.sleep(for: .milliseconds(200))   // several restart delays
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "no restart after a user stop")
    }

    func testGivesUpAfterExhaustingRetries() async {
        let fake = FakeCommandRunner()
        let notifier = FakeNotifier()
        let c = daemon()
        fake.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 1)]   // dies instantly, every time
        let m = makeManager(runner: fake, notifier: notifier)

        m.run(c)

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(fake.startedCommandIDs.count, 4, "initial start + 3 restarts")
        XCTAssertEqual(notifier.posted.filter { $0 == .watchdogGaveUp(name: "pf") }.count, 1)
        XCTAssertFalse(notifier.posted.contains { if case .daemonStopped = $0 { return true } else { return false } })

        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(fake.startedCommandIDs.count, 4, "gave up — no further restarts")
    }

    func testStableRunResetsFailureCounter() async {
        let fake = FakeCommandRunner()
        let c = daemon()
        let m = makeManager(runner: fake)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        fake.controller(for: c.id)!.terminate(1)                       // failure #1
        await sleepUntil { fake.startedCommandIDs.count == 2 }

        fake.controller(for: c.id)!.started(pid: 2)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        try? await Task.sleep(for: .milliseconds(250))                 // outlive stabilityWindow (150 ms)

        fake.controller(for: c.id)!.terminate(1)                       // death after a STABLE run
        await sleepUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) || fake.startedCommandIDs.count == 3 }
        await sleepUntil { fake.startedCommandIDs.count == 3 }
        XCTAssertNotEqual(m.watchdogPhases[c.id], .gaveUp,
                          "counter was reset by the stable run — attempts start over")
    }

    func testManualRunDuringRestartDelayIsNotDoubled() async {
        let fake = FakeCommandRunner()
        let c = daemon()
        let m = makeManager(runner: fake)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        fake.controller(for: c.id)!.terminate(1)                       // restart scheduled in 40 ms

        m.run(c)                                                       // user restarts by hand at once
        await yieldUntil { fake.startedCommandIDs.count == 2 }
        try? await Task.sleep(for: .milliseconds(150))                 // let the pending restart task fire
        XCTAssertEqual(fake.startedCommandIDs.count, 2,
                       "the pending watchdog restart must not start a second copy")
    }

    func testArmWhileRunningAndDisarmKeepsDaemonAlive() async {
        let fake = FakeCommandRunner()
        let c = daemon(watchdog: false)
        let m = makeManager(runner: fake)

        m.run(c)
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertNil(m.watchdogPhases[c.id])

        m.armWatchdog(c)                                               // arm without restarting
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)
        XCTAssertEqual(fake.startedCommandIDs.count, 1)

        m.disarmWatchdog(c.id)                                         // disarm keeps it running
        XCTAssertNil(m.watchdogPhases[c.id])
        XCTAssertEqual(m.states[c.id], .daemonRunning)

        fake.controller(for: c.id)!.terminate(1)
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "disarmed — death does not restart")
    }

    func testArmWatchdogStartsIdleDaemon() async {
        let fake = FakeCommandRunner()
        let c = daemon(watchdog: false)
        let m = makeManager(runner: fake)

        m.armWatchdog(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)
    }

    func testAdoptedDaemonIsRestartedWhenPIDDies() async {
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let c = daemon()
        reaper.orphanByCommand[c.command] = 4242
        reaper.alivePIDs = [4242]
        let m = makeManager(runner: fake, reaper: reaper)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed, "persisted flag arms the adopted daemon")

        reaper.alivePIDs = []                                          // the orphan died
        await sleepUntil { fake.startedCommandIDs.count == 1 }         // real relaunch
        fake.controller(for: c.id)!.started(pid: 7)
        await yieldUntil { m.states[c.id] == .daemonRunning }
    }

    // MARK: - Raised restart budget (maxWatchdogRestarts)

    /// A two-attempt base schedule so the extended tail is easy to tell apart from it.
    private static let shortBasePolicy = SupervisionPolicy(
        restartDelays: [.milliseconds(40), .milliseconds(40)],
        stabilityWindow: .milliseconds(150),
        adoptedPollInterval: .milliseconds(30),
        portFreePollInterval: .milliseconds(10),
        portFreeTimeout: .milliseconds(100),
        extendedRestartDelay: .milliseconds(40)
    )

    func testDefaultLimitStillGivesUpAfterTheBaseSchedule() async {
        let fake = FakeCommandRunner()
        let c = daemon()                                               // no maxWatchdogRestarts
        fake.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 1)]
        let m = makeManager(runner: fake, policy: Self.shortBasePolicy)
        m.run(c)

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(fake.startedCommandIDs.count, 3, "initial start + 2 base restarts")
    }

    func testRaisedLimitKeepsRetryingPastTheBaseSchedule() async {
        let fake = FakeCommandRunner()
        let notifier = FakeNotifier()
        var c = daemon()
        c.maxWatchdogRestarts = 5
        fake.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 1)]
        let m = makeManager(runner: fake, notifier: notifier, policy: Self.shortBasePolicy)

        m.run(c)

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(fake.startedCommandIDs.count, 6,
                       "initial start + 5 restarts (2 on the base schedule, 3 on the extended delay)")
        XCTAssertEqual(notifier.posted.filter { $0 == .watchdogGaveUp(name: "pf") }.count, 1)
    }

    func testExtendedDelayPacesRestartsAfterTheBaseScheduleIsExhausted() async {
        let fake = FakeCommandRunner()
        var c = daemon()
        c.maxWatchdogRestarts = 4
        fake.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 1)]
        var policy = Self.shortBasePolicy
        policy.extendedRestartDelay = .milliseconds(400)               // clearly slower than the base
        let m = makeManager(runner: fake, policy: policy)

        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 3 }         // initial + both base restarts

        try? await Task.sleep(for: .milliseconds(150))                 // several base delays' worth
        XCTAssertEqual(fake.startedCommandIDs.count, 3,
                       "attempt 3 must pace on extendedRestartDelay, not the base delays")

        await sleepUntil { fake.startedCommandIDs.count == 4 }
        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
    }

    // MARK: - Stability window vs the black-hole attempt lifetime

    func testDefaultStabilityWindowOutlivesATunnelAttempt() {
        // A black-holed tunnel attempt (firewall, a dead VDS) lives ~ConnectTimeout (10 s) plus
        // spawn/DNS. The window must exceed that, or the stability reset fires while the attempt
        // still looks alive — zeroing the counter between every attempt, so the give-up limit is
        // never reached and the tunnel restarts forever, ~every 12 s.
        XCTAssertGreaterThanOrEqual(SupervisionPolicy().stabilityWindow, .seconds(15),
                                    "the window must outlive the tunnel's ConnectTimeout")
    }

    func testFailureCounterSurvivesAttemptsThatDieInsideTheStabilityWindow() async throws {
        // The black-hole shape in fast time: every attempt lives 100 ms — longer than the base
        // restart delays, but INSIDE the 150 ms stability window (a real tunnel: ~10.5 s inside
        // the 15 s window). The counter must then grow to the limit and give up; a reset here
        // would restart the tunnel forever.
        let fake = FakeCommandRunner()
        var c = daemon()
        c.maxWatchdogRestarts = 3
        let m = makeManager(runner: fake, policy: Self.shortBasePolicy)

        m.run(c)
        for attempt in 1...4 {                                         // initial start + 3 restarts
            await sleepUntil { fake.startedCommandIDs.count == attempt }
            let ctrl = try XCTUnwrap(fake.controller(for: c.id))
            ctrl.started(pid: Int32(attempt))
            await yieldUntil { m.states[c.id] == .daemonRunning }
            try? await Task.sleep(for: .milliseconds(100))             // dies inside the window
            ctrl.terminate(1)
        }

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(fake.startedCommandIDs.count, 4,
                       "the counter survived every short-lived attempt — the limit was reached")
    }
}
