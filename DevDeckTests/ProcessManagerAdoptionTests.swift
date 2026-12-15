import XCTest
@testable import DevDeck

@MainActor
final class ProcessManagerAdoptionTests: XCTestCase {

    private func daemon(id: UUID = UUID(), name: String = "pf") -> Command {
        Command(id: id, name: name, command: "kubectl port-forward svc/foo 30090:8080", isDaemon: true)
    }

    /// A daemon with a known port — the shape whose fresh start goes through the proactive
    /// port pre-check, where a stale stop flag would be consumed and cancel the start.
    private func portDaemon() -> Command {
        Command(id: UUID(), name: "pf", command: "kubectl port-forward svc/x 8080:80",
                isDaemon: true, port: 8080)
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
        // Asserted AFTER .started is delivered: the banner would fire in apply(.started), so an
        // earlier check proves nothing. An automatic adoption restart posts nothing at all.
        XCTAssertTrue(notifier.posted.isEmpty,
                      "no banners for an automatic restart — not even daemonStarted")
    }

    func testLegacyRestartWithStuckPortSurfacesTheConflictPanel() async throws {
        // The survivor ignores SIGTERM: after the kill-and-wait the port is STILL occupied. The
        // start goes through the same PROACTIVE port check a user run gets, which raises the
        // conflict panel and never launches — with the watchdog off, too (the reactive check
        // cannot do this: a real process reports .started before it dies, so wasDaemonRunning
        // would already be true when the failure arrived).
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let inspector = FakePortInspector()
        inspector.occupants[1080] = PortOccupant(pid: 9001, processName: "ssh")   // never frees
        var c = migratedTunnel()
        c.watchdogEnabled = false   // the panel must not depend on the watchdog
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        await sleepUntil { m.portConflicts[c.id] != nil }
        XCTAssertEqual(m.portConflicts[c.id]?.occupant.pid, 9001)
        XCTAssertTrue(fake.startedCommandIDs.isEmpty,
                      "the proactive check blocks the launch — no doomed start")
        XCTAssertEqual(m.states[c.id], .idle)
    }

    func testStopDuringLegacyRestartWindowCancelsTheStart() async throws {
        // Inside the kill-and-wait window the row shows a stop button (no handle, no adopted
        // PID — only the .running marker). A stop (or a proxy deselect) lands while the port
        // wait is still running; the pending automatic start must honor it and leave the row
        // at rest instead of bringing the tunnel up against the user's will.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let inspector = FakePortInspector()
        inspector.occupants[1080] = PortOccupant(pid: 9001, processName: "ssh")   // never frees — the wait runs its full course
        let c = migratedTunnel()
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        XCTAssertEqual(m.states[c.id], .running, "the kill-and-wait window is open")
        m.stop(c.id)
        XCTAssertEqual(m.states[c.id], .idle, "the stale spinner is dropped at once")

        // The restart task finishes its kill-and-wait (SIGKILL escalation + both port-free
        // timeouts, ~200 ms here) and must find the stop: no start, ever.
        await sleepUntil { !reaper.forceKilled.isEmpty }   // the wait ran to the SIGKILL escalation
        try await Task.sleep(for: .milliseconds(400))      // let the second port-free timeout elapse
        XCTAssertTrue(fake.startedCommandIDs.isEmpty,
                      "an explicit stop during the window cancels the pending start")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertNil(m.portConflicts[c.id])

        // The flag must die with its scenario: after the cancelled restart a fresh run starts —
        // the consumed flag may not leak into it (the kill-and-wait task consumes the stop
        // BEFORE its states guard, which an earlier stop had already dropped to .idle).
        inspector.occupants[1080] = nil                    // the port is free for the fresh run
        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        XCTAssertEqual(m.states[c.id], .running,
                       "a fresh run after the cancelled restart is not eaten by the stale flag")
    }

    // MARK: - stop lifecycle (the flag must never outlive its scenario)

    func testStopDuringTheQuitWindowOfAnAdoptedDaemonReRunCancelsTheStart() async throws {
        // An adopted daemon (no managed run) re-run with appsToQuit: while the quit window is
        // open, the only stoppable things are the orphan PID and the window. The stop must do
        // BOTH — kill the orphan AND cancel the start — previously the adopted branch returned
        // before recording the pending stop, and the command launched once the apps closed.
        let runner = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "tunnel", command: "ssh -N -D 127.0.0.1:1080 host",
                        isDaemon: true,
                        appsToQuit: [AppRef(bundleID: "com.chrome", name: "Chrome")])
        reaper.orphanByCommand[c.command] = 9001   // plain adoption: matched by the current line
        let m = ProcessManager(runner: runner, notifier: FakeNotifier(), appController: apps,
                               reaper: reaper, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        await yieldUntil { m.states[c.id] == .daemonRunning }

        apps.gateNextQuit()                        // hold the quit window open
        m.run(c)                                   // re-run over the adopted daemon
        await yieldUntil { apps.quitCalls.count == 1 }
        XCTAssertEqual(m.states[c.id], .running, "the quit window shows a spinner — a stop has a target")
        m.stop(c.id)                               // lands while the quit is gated
        XCTAssertEqual(m.states[c.id], .idle)
        apps.releaseQuit()

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(runner.startedCommandIDs.isEmpty,
                      "the stop during the quit window cancelled the start")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertTrue(reaper.killed.contains(9001), "the orphan was killed too")
        XCTAssertTrue(apps.relaunchCalls.isEmpty)
    }

    func testStopInAKillAndWaitWindowDoesNotPoisonAFreshRun() async throws {
        // Interleave: a stop lands in the legacy kill-and-wait window; the user then starts
        // the command fresh. The fresh start's pre-check supersedes the window — the stop was
        // addressed to the window and dies with it, so the fresh start must happen.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let inspector = FakePortInspector()
        inspector.park(query: 1, forPort: 1080)              // the kill-and-wait's first poll parks
        let c = migratedTunnel()
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        await sleepUntil { inspector.queriedPorts.count == 1 }   // the kill-and-wait is parked
        XCTAssertEqual(m.states[c.id], .running)
        m.stop(c.id)                                         // addressed to the kill-and-wait window
        XCTAssertEqual(m.states[c.id], .idle)

        m.run(c)                                             // a fresh start supersedes the window
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        inspector.openGate()                                 // release the kill-and-wait's poll
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(fake.startedCommandIDs.count, 1,
                       "the fresh start happened; the superseded window stayed quiet")
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        ctrl.started(pid: 42)
        await yieldUntil { m.states[c.id] == .daemonRunning }
    }

    func testStopInAPrecheckWindowDoesNotPoisonTheNextStart() async throws {
        // Interleave: a stop lands in the pre-check window of start A; a fresh start B follows
        // immediately. B's window supersedes A's — the stop was addressed to A and dies with
        // it; B must start (the old shared-flag scheme let B consume A's stop and never start).
        let fake = FakeCommandRunner()
        let inspector = FakePortInspector()
        inspector.park(query: 1, forPort: 8080)
        let c = portDaemon()
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: FakeDaemonReaper(),
                               portInspector: inspector, policy: Self.fastPolicy)

        m.run(c)                                             // start A: its lsof is parked
        await sleepUntil { inspector.queriedPorts.count == 1 }
        m.stop(c.id)                                         // addressed to A's window
        XCTAssertEqual(m.states[c.id], .idle)

        m.run(c)                                             // start B: supersedes A
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        inspector.openGate()                                 // release A's parked lsof
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "B started; A's superseded window stayed quiet")
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        ctrl.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
    }

    func testAManualRunDuringTheKillAndWaitWindowWinsTheRow() async throws {
        // Adversarial interleave: while the legacy kill-and-wait polls the port, the user
        // starts the command manually. The manual run's pre-check takes over the row; the
        // automatic restart must yield — not overwrite the pre-check's registration and
        // discard the manual run in favor of its own (stale-snapshot, banner-less) launch.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let notifier = FakeNotifier()
        let inspector = FakePortInspector()
        inspector.park(query: 1, forPort: 1080)
        let c = migratedTunnel()
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: notifier, reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        await sleepUntil { inspector.queriedPorts.count == 1 }

        var manual = c
        manual.command = "ssh -N -D 127.0.0.1:1080 -o ServerAliveInterval=15 root@host.v2"
        m.run(manual)                                        // the manual run takes the row
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        inspector.openGate()                                 // the kill-and-wait resumes into a taken row
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(fake.startedCommandIDs.count, 1, "only the manual run launched")
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        XCTAssertEqual(ctrl.command.command, manual.command,
                       "the CURRENT line launches, not the automatic restart's snapshot")
        ctrl.started(pid: 42)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        // Asserted AFTER .started is delivered: a user run announces itself; the automatic
        // restart path would have stayed silent.
        XCTAssertEqual(notifier.posted, [.daemonStarted(name: manual.name)],
                       "the manual run's banner proves its start path survived the interception")
    }

    func testStopOnAnIdleOrFailedCommandLeavesNoFlagBehind() async throws {
        // The proxy manager calls stop() on every save/deselect — for a command that is already
        // down (never started, or failed/gave up earlier) that must be a no-op: a flag recorded
        // here would never meet a terminal event and would cancel the NEXT fresh start instead
        // (the pre-check consumes it before launching).
        let fake = FakeCommandRunner()
        let c = portDaemon()
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: FakeDaemonReaper(),
                               portInspector: FakePortInspector(), policy: Self.fastPolicy)

        m.stop(c.id)                                       // never started — the deselect shape
        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 1 }
        let ctrl = try XCTUnwrap(fake.controller(for: c.id))
        ctrl.started(pid: 1)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        ctrl.terminate(1)                                  // dies → .failed (no watchdog on this one)
        await yieldUntil { m.states[c.id] == .failed(code: 1) }

        m.stop(c.id)                                       // failed row — the save-over-a-dead-pair shape
        m.run(c)
        await sleepUntil { fake.startedCommandIDs.count == 2 }
        XCTAssertEqual(m.states[c.id], .running,
                       "the fresh start was not cancelled by a stale stop flag")
    }

    func testStopDuringPortPrecheckWindowCancelsTheStart() async throws {
        // The proactive pre-check's lsof window: the row shows a stop button, there is still no
        // handle, and startRun clears the run-stop intent unconditionally — so the pre-check
        // task itself must honor the stop before launching. The gate parks the pre-check's lsof
        // query (query #2 — the kill-and-wait's port-free poll is #1) while the stop lands.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let inspector = FakePortInspector()
        inspector.park(query: 2, forPort: 1080)
        let c = migratedTunnel()
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: FakeNotifier(), reaper: reaper,
                               portInspector: inspector, policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])
        await sleepUntil { inspector.queriedPorts.count == 2 }   // the pre-check's lsof is parked
        XCTAssertEqual(m.states[c.id], .running)
        m.stop(c.id)
        XCTAssertEqual(m.states[c.id], .idle,
                       "the spinner drops at once — the stop is addressed to this window")

        inspector.openGate()
        await sleepUntil { m.states[c.id] == .idle }
        XCTAssertTrue(fake.startedCommandIDs.isEmpty,
                      "a stop inside the pre-check window cancels the pending start")
        XCTAssertNil(m.portConflicts[c.id])
    }

    func testLegacyRestartWithAppsToQuitStaysSilent() async throws {
        // The migration deliberately keeps appsToQuit (memory freeing) on the migrated command —
        // and the appsToQuit branch of launch() used to drop the notifiesStart flag, so the quiet
        // automatic restart announced itself with a banner. Asserted AFTER .started is delivered:
        // the banner fires in apply(.started), an earlier check proves nothing.
        let fake = FakeCommandRunner()
        let reaper = FakeDaemonReaper()
        let notifier = FakeNotifier()
        let apps = FakeAppController()
        apps.willQuit = ["com.example.hog"]
        var c = migratedTunnel()
        c.appsToQuit = [AppRef(bundleID: "com.example.hog", name: "Memory Hog")]
        reaper.orphanByCommand[c.legacyCommandString!] = 9001
        let m = ProcessManager(runner: fake, notifier: notifier, appController: apps, reaper: reaper,
                               portInspector: FakePortInspector(), policy: Self.fastPolicy)

        m.adoptSurvivingDaemons(commands: [c.id: c])

        await sleepUntil { fake.startedCommandIDs.count == 1 }
        let started = try XCTUnwrap(fake.controller(for: c.id))
        started.started(pid: 42)
        await yieldUntil { m.states[c.id] == .daemonRunning }
        XCTAssertEqual(apps.quitCalls, [["com.example.hog"]], "memory freeing ran before the start")
        XCTAssertTrue(notifier.posted.isEmpty,
                      "no banners for an automatic restart — not even daemonStarted")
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
