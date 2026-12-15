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

    func testWatchdogRestartYieldsToAManualStartWindow() async throws {
        // A death schedules a restart; during the pause the user starts the command manually
        // (a fresh pre-check window, parked so it is still open when the delay expires). The
        // automatic restart must yield: no stale-snapshot launch over the user's start — the
        // manual start launches the EDITED line and begins a new attempt series.
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        inspector.park(query: 2, forPort: 8080)   // the manual run's pre-check parks (query 1 = first run)
        var c = daemon(port: 8080)
        c.maxWatchdogRestarts = 3
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: FakeDaemonReaper(),
                               portInspector: inspector, policy: Self.fastPolicy)

        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        fake.controller(for: c.id)!.terminate(1)   // death → restart scheduled, 40 ms away
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }

        var edited = c
        edited.command = "kubectl port-forward svc/y 9090:90"
        m.run(edited)                              // the user's start takes the row mid-backoff
        await sleepUntil { inspector.queriedPorts.count == 2 }
        try await Task.sleep(for: .milliseconds(120))   // well past the 40 ms delay
        XCTAssertEqual(fake.startedCommandIDs.count, 1,
                       "the automatic restart never fired into the user's window")

        inspector.openGate()                       // release the manual pre-check
        await sleepUntil { fake.startedCommandIDs.count == 2 }
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        XCTAssertEqual(ctrl.command.command, edited.command,
                       "the EDITED line launches — the restart did not take the row")
        ctrl.started(pid: 2)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)

        // The counter reset is observable in the NEXT death's attempt number: a fresh user
        // series restarts at attempt 1 — a carried-over counter would schedule attempt 2.
        fake.controller(for: c.id)!.terminate(1)
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }
    }

    func testDismissAfterManualStartInBackoffDisarmsTheWatchdog() async {
        // A death schedules a restart; the user's manual start supersedes it (the window
        // normalizes the backoff phase to .armed) but hits an occupied port — the panel.
        // Declining the start must disarm the watchdog honestly: an armed phase with no
        // restart task and no pause would be an inert lie about supervision.
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        let c = daemon(port: 8080)
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: FakeDaemonReaper(),
                               portInspector: inspector, policy: Self.fastPolicy)

        m.run(c)                                   // query 1 = the first run's pre-check (free)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        inspector.park(query: 2, forPort: 8080)    // the manual run's pre-check parks
        inspector.occupants[8080] = PortOccupant(pid: 555, processName: "python3")
        fake.controller(for: c.id)!.terminate(1)   // death → restart scheduled, 40 ms away
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }

        m.run(c)                                   // the window registers synchronously
        XCTAssertEqual(m.watchdogPhases[c.id], .armed,
                       "the window normalized the backoff phase")
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "the parked pre-check has not launched")

        inspector.openGate()                       // the pre-check sees the occupant → panel
        await sleepUntil { m.portConflicts[c.id] != nil }

        m.dismissPortConflict(c.id)
        XCTAssertNil(m.watchdogPhases[c.id], "declining the start disarms the watchdog")
        try? await Task.sleep(for: .milliseconds(150))   // several restart delays
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "no restart fires after the dismissal")
        XCTAssertNil(m.watchdogPhases[c.id])
    }

    func testRejectedLaunchReschedulesTheWatchdog() async throws {
        // A manual start in backoff whose launch is REJECTED (a sudo daemon) fails the row
        // without the arming block running. The armed watchdog must resume supervising —
        // the rescheduled restart brings back the command it was watching (the counter is
        // preserved: the reschedule is attempt 2, not a reset attempt 1).
        let fake = FakeCommandRunner()
        let c = daemon(port: 8080)
        let m = makeManager(runner: fake)

        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        fake.controller(for: c.id)!.terminate(1)   // death → restart scheduled
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }

        var edited = c
        edited.needsSudo = true                    // the launch will be rejected
        m.run(edited)
        await yieldUntil { m.states[c.id] == .failed(code: -1) }
        XCTAssertEqual(m.watchdogPhases[c.id], .restarting(attempt: 2),
                       "the rejected launch rescheduled the watchdog, counter preserved")

        await sleepUntil { fake.startedCommandIDs.count == 2 }
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        XCTAssertEqual(ctrl.command.command, c.command,
                       "the previously supervised command came back, not the rejected edit")
        ctrl.started(pid: 2)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)
    }

    func testStartWindowRegisteredDuringTheRestartPortCheckSupersedesIt() async throws {
        // The race: the restart task is past its sleep and INSIDE its port check when the
        // user's start registers its window. The registration must cancel the in-flight task
        // (its entry is still set — it is only removed when the restart actually fires) and
        // normalize the backoff phase, so no .restarting is left without a live task; the
        // window then launches normally and the superseded restart never fires into it.
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        inspector.park(query: 2, forPort: 8080)    // query 2 = the restart task's port check
        let c = daemon(port: 8080)
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: FakeDaemonReaper(),
                               portInspector: inspector, policy: Self.fastPolicy)

        m.run(c)                                   // query 1 = the first run's pre-check (free)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        fake.controller(for: c.id)!.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }

        fake.controller(for: c.id)!.terminate(1)   // death → restart scheduled, 40 ms away
        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }
        await sleepUntil { inspector.queriedPorts.count == 2 }   // parked inside its check

        var edited = c
        edited.command = "kubectl port-forward svc/y 9090:90"
        m.run(edited)                              // the window registers while the gate is closed
        XCTAssertEqual(m.watchdogPhases[c.id], .armed,
                       "the window normalized the backoff phase mid-check")

        inspector.openGate()                       // release the restart's check and the window's launch
        await sleepUntil { fake.startedCommandIDs.count == 2 }
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        XCTAssertEqual(ctrl.command.command, edited.command,
                       "the USER's start launched, not the stale snapshot")
        ctrl.started(pid: 2)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(m.watchdogPhases[c.id], .armed)

        try? await Task.sleep(for: .milliseconds(120))   // well past any restart delay
        XCTAssertEqual(fake.startedCommandIDs.count, 2, "the superseded restart never fired")
        XCTAssertEqual(m.watchdogPhases[c.id], .armed, "no .restarting left without a live task")

        m.stop(c.id)                               // the window's stop is not eaten either
        await yieldUntil { m.states[c.id] == .idle }
        try? await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(fake.startedCommandIDs.count, 2, "the stop holds — no restart after it")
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

    func testDefaultStabilityWindows() {
        // Ordinary daemons keep the 10 s semantics (a daemon stable for 10 s is stable). Proxy
        // daemons get the extended window: a heuristic sized for the realistic worst-case
        // attempt — a working resolver and one or two addresses (~45–75 s), plus the keepalive
        // death. It is deliberately NOT raised to cover the pathological mode (unbounded DNS,
        // many addresses) — see testProxyAttemptOutlivingTheExtendedWindowResetsTheCounter.
        XCTAssertEqual(SupervisionPolicy().stabilityWindow, .seconds(10))
        XCTAssertGreaterThanOrEqual(SupervisionPolicy().extendedStabilityWindow, .seconds(120))
    }

    func testProxyAttemptOutlivingTheExtendedWindowResetsTheCounter() async throws {
        // The documented limitation, in fast time: the extended window is a heuristic, not a
        // health guarantee. An attempt that outlives it (a pathological connect: unbounded DNS,
        // many addresses) counts as stable — the counter resets and the give-up limit stretches.
        // One attempt surviving the window proves the reset: the next death must schedule
        // attempt 1 again, not attempt 2.
        let fake = FakeCommandRunner()
        var policy = Self.shortBasePolicy
        policy.extendedStabilityWindow = .milliseconds(150)
        var c = daemon()
        c.maxWatchdogRestarts = 3
        let m = makeManager(runner: fake, policy: policy)

        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        ctrl.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        try? await Task.sleep(for: .milliseconds(250))   // outlive the 150 ms extended window
        ctrl.terminate(1)

        await yieldUntil { m.watchdogPhases[c.id] == .restarting(attempt: 1) }
        XCTAssertEqual(fake.startedCommandIDs.count, 1,
                       "the reset fired — the next restart is attempt 1, the limit stretched")
    }

    func testStabilityWindowResolutionFollowsTheCommand() {
        // The proxy-daemon marker is maxWatchdogRestarts != nil (tunnel, bridge, gost).
        let policy = SupervisionPolicy()
        var proxy = daemon()
        proxy.maxWatchdogRestarts = 3
        XCTAssertEqual(policy.stabilityWindow(for: daemon()), policy.stabilityWindow)
        XCTAssertEqual(policy.stabilityWindow(for: proxy), policy.extendedStabilityWindow)
    }

    func testProxyAttemptsOutlivingTheOrdinaryWindowStillReachGiveUp() async throws {
        // The Major regression, in fast time: every attempt lives 400 ms — OUTSIDE the ordinary
        // window (200 ms; a real tunnel: a ~20–30 s connect plus the 45 s keepalive death) but
        // INSIDE the extended one (600 ms). With one shared window the reset fired mid-attempt,
        // zeroing the counter between every attempt — the limit was never reached and the tunnel
        // restarted forever. Per-command windows: the counter survives, give-up fires.
        let fake = FakeCommandRunner()
        var policy = Self.shortBasePolicy
        policy.stabilityWindow = .milliseconds(200)
        policy.extendedStabilityWindow = .milliseconds(600)
        var c = daemon()
        c.maxWatchdogRestarts = 3
        let m = makeManager(runner: fake, policy: policy)

        m.run(c)
        for attempt in 1...4 {                                         // initial start + 3 restarts
            await sleepUntil { fake.startedCommandIDs.count == attempt }
            let ctrl = try XCTUnwrap(fake.controller(for: c.id))
            ctrl.started(pid: Int32(attempt))
            await yieldUntil { m.states[c.id] == .daemonRunning }
            try? await Task.sleep(for: .milliseconds(400))             // dies outside the ordinary window
            ctrl.terminate(1)
        }

        await sleepUntil { m.watchdogPhases[c.id] == .gaveUp }
        XCTAssertEqual(fake.startedCommandIDs.count, 4,
                       "the counter survived every long-lived attempt — the limit was reached")
    }

    func testOrdinaryDaemonAttemptsOutlivingTheWindowStillResetTheCounter() async throws {
        // Ordinary daemons keep the documented semantics: an attempt that outlives the ordinary
        // stability window counts as stable — the counter resets (the window change must not
        // turn a 12-second daemon into a "failure"). The limit here is 2, so reaching attempt 4
        // proves the resets happened — without them, give-up would have fired at attempt 3.
        let fake = FakeCommandRunner()
        var policy = Self.shortBasePolicy
        policy.stabilityWindow = .milliseconds(100)
        policy.extendedStabilityWindow = .milliseconds(600)
        let c = daemon()                                               // no maxWatchdogRestarts → limit 2
        let m = makeManager(runner: fake, policy: policy)

        m.run(c)
        for attempt in 1...4 {
            await sleepUntil { fake.startedCommandIDs.count == attempt }
            XCTAssertNotEqual(m.watchdogPhases[c.id], .gaveUp,
                              "attempt \(attempt) started — the counter was reset, no give-up")
            let ctrl = try XCTUnwrap(fake.controller(for: c.id))
            ctrl.started(pid: Int32(attempt))
            await yieldUntil { m.states[c.id] == .daemonRunning }
            try? await Task.sleep(for: .milliseconds(300))             // outlive the 100 ms window
            ctrl.terminate(1)
        }
        XCTAssertNotEqual(m.watchdogPhases[c.id], .gaveUp)
    }

    func testFailureCounterSurvivesAttemptsThatDieInsideTheStabilityWindow() async throws {
        // The black-hole shape in fast time: every attempt lives 100 ms — longer than the base
        // restart delays, but INSIDE the extended stability window (a real tunnel: a ~45–75 s
        // attempt inside the 120 s heuristic window). The counter must then grow to the limit
        // and give up; a reset here would restart the tunnel forever.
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
