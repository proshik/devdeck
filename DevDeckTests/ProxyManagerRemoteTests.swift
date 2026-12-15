import XCTest
import Observation
@testable import DevDeck

/// Remote (SSH) proxy lifecycle: selecting one holds TWO daemons — the user-visible ssh tunnel
/// and the synthetic bridge — and everything downstream (routing, the env file for `dp`) resolves
/// to the bridge's loopback endpoint only while both are alive.
@MainActor
final class ProxyManagerRemoteTests: XCTestCase {

    private var dir: URL!
    private var url: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DevDeckTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("config.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private static let fastPolicy = SupervisionPolicy(
        restartDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)],
        stabilityWindow: .milliseconds(150),
        adoptedPollInterval: .milliseconds(30),
        portFreePollInterval: .milliseconds(10),
        portFreeTimeout: .milliseconds(100)
    )

    @MainActor
    private struct Rig {
        let manager: ProxyManager
        let store: CommandStore
        let processManager: ProcessManager
        let runner: FakeCommandRunner
        let inspector: FakePortInspector
        let bridgeConfig: FakePrivateFile
        let envFile: FakePrivateFile

        /// The remote proxy created through the manager's own add flow.
        var remote: RemoteProxy { store.config.remoteProxies[0] }
        var tunnelController: FakeCommandRunner.Controller? {
            remote.tunnelCommandID.flatMap { runner.controller(for: $0) }
        }
        var bridgeController: FakeCommandRunner.Controller? {
            runner.controller(for: RemoteProxy.bridgeDaemonID)
        }

        /// Drive both daemons to `daemonRunning`, the state routing requires.
        func bringBothUp() async {
            await sleepUntil({ runner.startedCommandIDs.count >= 2 },
                             message: "tunnel and bridge were not both launched")
            tunnelController?.started(pid: 42)
            bridgeController?.started(pid: nil)
            await yieldUntil {
                guard let tunnelID = remote.tunnelCommandID else { return false }
                return processManager.states[tunnelID] == .daemonRunning
                    && processManager.states[RemoteProxy.bridgeDaemonID] == .daemonRunning
            }
        }
    }

    private func makeRig(lanIP: String? = "192.168.1.42",
                         policy: SupervisionPolicy = ProxyManagerRemoteTests.fastPolicy) -> Rig {
        let store = CommandStore(configURL: url)
        let runner = FakeCommandRunner()
        let inspector = FakePortInspector()
        let processManager = ProcessManager(runner: runner, notifier: FakeNotifier(),
                                           reaper: FakeDaemonReaper(),
                                           portInspector: inspector,
                                           policy: policy)
        let bridgeConfig = FakePrivateFile(url: URL(fileURLWithPath: "/fake/proxy-bridge.json"))
        let envFile = FakePrivateFile()
        let manager = ProxyManager(
            discovering: FakeProxyDiscovering(),
            advertiser: FakeProxyAdvertising(),
            credentials: FakeProxyCredentialStore(),
            lanIP: { lanIP },
            gostPath: { _ in nil },
            exitIPProbe: { _ in nil },
            exitIPRetryDelay: .milliseconds(1),
            envFile: envFile,
            shareConfigFile: FakePrivateFile(),
            bridgeConfigFile: bridgeConfig
        )
        manager.store = store
        manager.processManager = processManager
        return Rig(manager: manager, store: store, processManager: processManager,
                   runner: runner, inspector: inspector, bridgeConfig: bridgeConfig, envFile: envFile)
    }

    /// Add through the manager and select — the setup most tests start from.
    private func addAndSelect(_ rig: Rig) {
        rig.manager.addRemoteProxy(name: "vds", destination: "user@vds",
                                   localPort: 18888, socksPort: 1080)
        rig.manager.setActiveRemoteProxy(rig.remote)
    }

    /// Regression (a8b9c51): deselecting proxy A must not stop proxy B's tunnel. The old
    /// stopRemote resolved the tunnel through the (already cleared) selection, missed, and
    /// tore down EVERY linked tunnel — including one the user started manually.
    func testDeselectStopsOnlyTheDeselectedProxiesDaemons() async throws {
        let rig = makeRig()
        rig.manager.addRemoteProxy(name: "a", destination: "user@a", localPort: 18888, socksPort: 1080)
        rig.manager.addRemoteProxy(name: "b", destination: "user@b", localPort: 18889, socksPort: 1081)
        rig.manager.setActiveRemoteProxy(rig.store.config.remoteProxies[0])
        await rig.bringBothUp()
        let aTunnel = try XCTUnwrap(rig.store.config.remoteProxies[0].tunnelCommandID)
        let bTunnel = try XCTUnwrap(rig.store.config.remoteProxies[1].tunnelCommandID)

        // B's tunnel is a regular visible daemon — start it by hand, as the user would.
        let bCommand = try XCTUnwrap(rig.store.commandsByID[bTunnel])
        rig.processManager.run(bCommand)
        await sleepUntil { rig.runner.startedCommandIDs.contains(bTunnel) }
        rig.runner.controller(for: bTunnel)?.started(pid: 77)
        await yieldUntil { rig.processManager.states[bTunnel] == .daemonRunning }

        rig.manager.setActiveRemoteProxy(nil)

        await yieldUntil { rig.processManager.states[aTunnel] == .idle }
        XCTAssertEqual(rig.processManager.states[bTunnel], .daemonRunning,
                       "deselecting A must not stop B's manually started tunnel")
        XCTAssertNil(rig.processManager.portConflicts[bTunnel], "B's panel is B's business")
        XCTAssertEqual(rig.processManager.states[RemoteProxy.bridgeDaemonID], .idle,
                       "the bridge is shared — it goes down with the deselection")
        XCTAssertEqual(rig.store.config.remoteProxies.count, 2, "only the selection was cleared")
    }

    // MARK: - stopRemote call sites: a bystander's tunnel is never touched

    /// Two proxies: A selected and up (tunnel + bridge), B's tunnel started by hand — the
    /// setup for asserting that an operation on the ACTIVE proxy resolves its stopRemote
    /// from its own remote and never touches a bystander's daemons.
    private func addPairWithManuallyStartedBystander() async throws -> (rig: Rig, aTunnel: UUID, bTunnel: UUID) {
        let rig = makeRig()
        rig.manager.addRemoteProxy(name: "a", destination: "user@a", localPort: 18888, socksPort: 1080)
        rig.manager.addRemoteProxy(name: "b", destination: "user@b", localPort: 18889, socksPort: 1081)
        rig.manager.setActiveRemoteProxy(rig.store.config.remoteProxies[0])
        await rig.bringBothUp()
        let aTunnel = try XCTUnwrap(rig.store.config.remoteProxies[0].tunnelCommandID)
        let bTunnel = try XCTUnwrap(rig.store.config.remoteProxies[1].tunnelCommandID)

        // B's tunnel is a regular visible daemon — start it by hand, as the user would.
        let bCommand = try XCTUnwrap(rig.store.commandsByID[bTunnel])
        rig.processManager.run(bCommand)
        await sleepUntil { rig.runner.startedCommandIDs.contains(bTunnel) }
        rig.runner.controller(for: bTunnel)?.started(pid: 77)
        await yieldUntil { rig.processManager.states[bTunnel] == .daemonRunning }
        return (rig, aTunnel, bTunnel)
    }

    private func assertBystanderUntouched(_ rig: Rig, _ bTunnel: UUID, startedBefore: Int,
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(rig.processManager.states[bTunnel], .daemonRunning,
                       "the bystander's manually started tunnel must survive", file: file, line: line)
        XCTAssertEqual(rig.runner.startedCommandIDs.filter { $0 == bTunnel }.count, startedBefore,
                       "the bystander's tunnel was never started again", file: file, line: line)
        XCTAssertNil(rig.processManager.portConflicts[bTunnel],
                     "the bystander's panel is its own business", file: file, line: line)
    }

    /// Switching A → B stops A's pair (resolved from the PREVIOUS remote) and brings B's up;
    /// B's already-live tunnel is preempted by that restart cycle (forceRestart) — but with
    /// B's OWN command, never with A's line, and A's tunnel stays down.
    func testSwitchStopsOnlyThePreviousProxiesDaemons() async throws {
        let (rig, aTunnel, bTunnel) = try await addPairWithManuallyStartedBystander()
        let bLine = rig.store.commandsByID[bTunnel]?.command

        rig.manager.setActiveRemoteProxy(rig.store.config.remoteProxies[1])

        await yieldUntil { rig.processManager.states[aTunnel] == .idle }
        await sleepUntil { rig.runner.startedCommandIDs.filter { $0 == bTunnel }.count == 2 }
        rig.runner.controller(for: bTunnel)?.started(pid: 78)
        await sleepUntil {
            rig.runner.startedCommandIDs.filter { $0 == RemoteProxy.bridgeDaemonID }.count == 2
        }
        rig.runner.controller(for: RemoteProxy.bridgeDaemonID)?.started(pid: nil)
        await yieldUntil {
            rig.processManager.states[bTunnel] == .daemonRunning
                && rig.processManager.states[RemoteProxy.bridgeDaemonID] == .daemonRunning
        }

        XCTAssertEqual(rig.runner.controller(for: bTunnel)?.command.command, bLine,
                       "the switch relaunched B's OWN tunnel — the stop resolution never crossed")
        XCTAssertEqual(rig.runner.startedCommandIDs.filter { $0 == aTunnel }.count, 1,
                       "A's tunnel was stopped and never relaunched")
        XCTAssertNil(rig.processManager.portConflicts[bTunnel], "B's panel is B's business")
        XCTAssertEqual(rig.store.config.settings.activeRemoteProxyID,
                       rig.store.config.remoteProxies[1].id)
    }

    /// Saving the ACTIVE proxy restarts its pair; a bystander's manually started tunnel is
    /// not part of that cycle in any way.
    func testSaveRestartsOnlyTheSavedProxiesDaemons() async throws {
        let (rig, aTunnel, bTunnel) = try await addPairWithManuallyStartedBystander()

        rig.manager.saveRemoteProxy(rig.store.config.remoteProxies[0])

        await sleepUntil { rig.runner.startedCommandIDs.filter { $0 == aTunnel }.count == 2 }
        await sleepUntil {
            rig.runner.startedCommandIDs.filter { $0 == RemoteProxy.bridgeDaemonID }.count == 2
        }
        assertBystanderUntouched(rig, bTunnel, startedBefore: 1)
    }

    /// Deleting the ACTIVE proxy stops its pair and removes its command; a bystander's
    /// manually started tunnel outlives the deletion.
    func testDeleteStopsOnlyTheDeletedProxiesDaemons() async throws {
        let (rig, aTunnel, bTunnel) = try await addPairWithManuallyStartedBystander()
        let aRemote = rig.store.config.remoteProxies[0]

        rig.manager.deleteRemoteProxy(aRemote, alsoTunnelCommand: true)

        await yieldUntil {
            rig.processManager.states[aTunnel] == .idle
                && rig.processManager.states[RemoteProxy.bridgeDaemonID] == .idle
        }
        assertBystanderUntouched(rig, bTunnel, startedBefore: 1)
        XCTAssertEqual(rig.store.config.remoteProxies.count, 1, "only A was deleted")
        XCTAssertNil(rig.store.commandsByID[aTunnel], "the tunnel command went with the proxy")
    }

    /// A discovered proxy displacing the remote selection stops the remote's pair (resolved
    /// from the still-current selection); a bystander's manually started tunnel is not touched.
    func testDisplacementStopsOnlyTheRemoteProxiesDaemons() async throws {
        let (rig, aTunnel, bTunnel) = try await addPairWithManuallyStartedBystander()
        let discovered = DiscoveredProxy(name: "peer", host: "192.168.1.9", port: 18080,
                                         authRequired: false, exitIP: nil,
                                         proto: "http+socks", schema: 1)

        rig.manager.setActiveProxy(discovered)

        await yieldUntil {
            rig.processManager.states[aTunnel] == .idle
                && rig.processManager.states[RemoteProxy.bridgeDaemonID] == .idle
        }
        assertBystanderUntouched(rig, bTunnel, startedBefore: 1)
        XCTAssertNil(rig.store.config.settings.activeRemoteProxyID, "the remote selection was displaced")
        XCTAssertEqual(rig.store.config.settings.activeProxyName, "peer")
    }

    // MARK: - Creation

    func testAddRemoteProxyCreatesLinkedTunnelCommand() {
        let rig = makeRig()

        rig.manager.addRemoteProxy(name: "vds", destination: "user@vds",
                                   localPort: 18888, socksPort: 1080)

        let remote = rig.remote
        XCTAssertEqual(remote.name, "vds")
        let tunnelID = remote.tunnelCommandID
        let command = tunnelID.flatMap { rig.store.commandsByID[$0] }
        XCTAssertEqual(command?.command,
                       "ssh -N -D 127.0.0.1:1080 -o ServerAliveInterval=15 -o ServerAliveCountMax=3"
                           + " -o ExitOnForwardFailure=yes -o ConnectTimeout=10 user@vds")
        XCTAssertEqual(command?.isDaemon, true)
        XCTAssertEqual(command?.watchdogEnabled, true, "the tunnel must self-heal like any daemon")
        XCTAssertEqual(command?.port, 1080, "the occupied-port machinery guards the SOCKS port")
    }

    // MARK: - Lifecycle

    /// Switching straight from one remote proxy to another must not leave the first tunnel running
    /// or the bridge listening on the first proxy's port.
    func testSwitchingRemoteToRemoteStopsTheOldTunnelAndRestartsTheBridge() async throws {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()
        let first = rig.remote
        let firstTunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.addRemoteProxy(name: "vds2", destination: "user@vds2", localPort: 18889, socksPort: 1081)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })

        rig.manager.setActiveRemoteProxy(second)

        XCTAssertEqual(firstTunnel.stopCount, 1, "the previous tunnel must not outlive its selection")
        await sleepUntil({ rig.runner.startedCommandIDs.contains(second.tunnelCommandID!) },
                         message: "the new tunnel was not launched")
        XCTAssertEqual(rig.runner.startedCommandIDs.filter { $0 == RemoteProxy.bridgeDaemonID }.count, 2,
                       "the bridge restarts for the new proxy")
        XCTAssertEqual(rig.bridgeController?.command.port, 18889)
        XCTAssertEqual(rig.bridgeConfig.contents?.contains(#""upstreamSocks":"127.0.0.1:1081""#), true)
        XCTAssertNotEqual(first.id, second.id)
    }

    /// Two remote proxies on the same ports (the add form's defaults): the new tunnel starts only
    /// once the old one has exited, so the port pre-check does not see the old ssh and refuse.
    func testSwitchingBetweenRemotesOnTheSamePortsWaitsForTheOldPair() async throws {
        let rig = makeRig()
        rig.runner.autoTerminateOnStopCode = nil   // read at launch: the old pair takes its time to exit
        addAndSelect(rig)
        await rig.bringBothUp()
        let firstTunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.addRemoteProxy(name: "vds2", destination: "user@vds2", localPort: 18888, socksPort: 1080)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })

        rig.manager.setActiveRemoteProxy(second)
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(rig.runner.startedCommandIDs.contains(second.tunnelCommandID!),
                       "the new tunnel must not start while the old one still holds the port")

        firstTunnel.terminate(143)
        rig.bridgeController?.terminate(0)
        await sleepUntil({ rig.runner.startedCommandIDs.contains(second.tunnelCommandID!) },
                         message: "the new tunnel did not start after the old one exited")
        XCTAssertNil(rig.processManager.portConflicts[second.tunnelCommandID!])
        XCTAssertEqual(rig.store.config.settings.activeRemoteProxyID, second.id)
    }

    /// The tray's indicator observes `activeProxy?.isLive`. While a deferred start waits, the
    /// read must still reach `processManager.states` — returning at the pending-start guard
    /// registers no observation at all, and the overlay stays dim after the pair comes up until
    /// an unrelated mutation happens to re-arm the tracking.
    func testIndicatorObservationDuringADeferredStartTracksTheDaemonStates() async throws {
        final class Flag: @unchecked Sendable { var fired = false }
        let rig = makeRig()
        rig.runner.autoTerminateOnStopCode = nil   // the old pair exits only when the test terminates it
        addAndSelect(rig)
        await rig.bringBothUp()
        let firstTunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.addRemoteProxy(name: "vds2", destination: "user@vds2", localPort: 18888, socksPort: 1080)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })

        rig.manager.setActiveRemoteProxy(second)   // the old pair is still up → the start defers
        XCTAssertEqual(rig.manager.pendingRemoteStart, second.id)
        XCTAssertEqual(rig.manager.activeProxy?.isLive, false, "the deferred start is not usable yet")

        // The registration the tray makes while the start is pending: the answer is "not live",
        // but the read must touch the daemon states so the coming-up mutation is seen.
        let flag = Flag()
        withObservationTracking { _ = rig.manager.activeProxy?.isLive } onChange: { flag.fired = true }

        firstTunnel.terminate(143)
        rig.bridgeController?.terminate(0)
        await sleepUntil({ rig.runner.startedCommandIDs.contains(second.tunnelCommandID!) },
                         message: "the new tunnel did not start after the old one exited")
        XCTAssertTrue(flag.fired,
                      "a states mutation must reach an observation registered during the deferred start")

        // And the indicator's answer flips to live once the new pair is up.
        try XCTUnwrap(rig.runner.controller(for: second.tunnelCommandID!)).started(pid: 43)
        rig.bridgeController?.started(pid: nil)
        await yieldUntil { rig.manager.activeProxy?.isLive == true }
    }

    /// A tunnel that died with the watchdog armed sits in `.failed` while the restart task
    /// sleeps out its pause. Deselecting the proxy must tear that down: `stop()` is a no-op
    /// for the dead row but deactivates the watchdog — the sleeping restart must never raise
    /// a deselected tunnel (no bridge, no env file, unwatched).
    func testDeselectDuringWatchdogBackoffDisarmsTheRestart() async throws {
        let backoffPolicy = SupervisionPolicy(
            restartDelays: [.seconds(5), .seconds(5), .seconds(5)],   // the backoff window stays open
            stabilityWindow: .milliseconds(150),
            adoptedPollInterval: .milliseconds(30),
            portFreePollInterval: .milliseconds(10),
            portFreeTimeout: .milliseconds(100))
        let rig = makeRig(policy: backoffPolicy)
        addAndSelect(rig)
        await rig.bringBothUp()
        let tunnelID = try XCTUnwrap(rig.remote.tunnelCommandID)

        rig.tunnelController?.terminate(1)   // dies → the watchdog schedules a restart, 5 s away
        await yieldUntil { rig.processManager.watchdogPhases[tunnelID] == .restarting(attempt: 1) }
        XCTAssertEqual(rig.processManager.states[tunnelID], .failed(code: 1))

        rig.manager.setActiveRemoteProxy(nil)

        try await Task.sleep(for: .milliseconds(200))   // well short of the 5 s pause
        XCTAssertEqual(rig.runner.startedCommandIDs.filter { $0 == tunnelID }.count, 1,
                       "the backed-off restart must not raise the deselected tunnel")
        XCTAssertNil(rig.processManager.watchdogPhases[tunnelID], "the watchdog is discharged")
        XCTAssertEqual(rig.processManager.states[tunnelID], .failed(code: 1))
    }

    /// A tunnel paused on a port conflict (watchdog `.pausedOnConflict`, panel up): deselect
    /// must clear the panel too — its "Kill & start" would otherwise raise the deselected
    /// tunnel later.
    func testDeselectClearsTheTunnelsConflictPanel() async throws {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()
        let tunnelID = try XCTUnwrap(rig.remote.tunnelCommandID)
        rig.inspector.occupants[1080] = PortOccupant(pid: 4242, processName: "ssh")
        rig.tunnelController?.terminate(1)
        await yieldUntil { rig.processManager.watchdogPhases[tunnelID] == .pausedOnConflict }
        XCTAssertNotNil(rig.processManager.portConflicts[tunnelID])

        rig.manager.setActiveRemoteProxy(nil)

        XCTAssertNil(rig.processManager.portConflicts[tunnelID],
                     "the panel must not outlive the deselection")
        XCTAssertNil(rig.processManager.watchdogPhases[tunnelID])
    }

    /// Choosing the same proxy again while its start waits joins that start: no early pre-check
    /// against the old ssh, and the route is not usable until the new pair is up.
    func testReselectingDuringAPendingSwitchJoinsIt() async throws {
        let rig = makeRig()
        rig.runner.autoTerminateOnStopCode = nil   // read at launch: the old pair takes its time to exit
        addAndSelect(rig)
        await rig.bringBothUp()
        let firstTunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.addRemoteProxy(name: "vds2", destination: "user@vds2", localPort: 18888, socksPort: 1080)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })
        rig.manager.setActiveRemoteProxy(second)
        rig.manager.setActiveRemoteProxy(second)
        XCTAssertEqual(rig.manager.pendingRemoteStart, second.id)
        XCTAssertFalse(rig.runner.startedCommandIDs.contains(second.tunnelCommandID!))
        XCTAssertEqual(rig.manager.routing(for: Command(name: "x", command: "x", routeThroughProxy: true)), .unavailable,
                       "the bridge still running is the previous proxy's")
        firstTunnel.terminate(143)
        rig.bridgeController?.terminate(0)
        await sleepUntil({ rig.runner.startedCommandIDs.contains(second.tunnelCommandID!) })
        XCTAssertEqual(rig.runner.startedCommandIDs.filter { $0 == second.tunnelCommandID! }.count, 1)
        XCTAssertNil(rig.manager.pendingRemoteStart)
    }

    /// A → B → C while A's tunnel still exits: C waits for A too, not only for B.
    func testAThirdChoiceStillWaitsForTheFirstTunnel() async throws {
        let rig = makeRig()
        rig.runner.autoTerminateOnStopCode = nil
        addAndSelect(rig)
        await rig.bringBothUp()
        let firstTunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.addRemoteProxy(name: "vds2", destination: "u@2", localPort: 18888, socksPort: 1080)
        rig.manager.addRemoteProxy(name: "vds3", destination: "u@3", localPort: 18888, socksPort: 1080)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })
        let third = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds3" })
        rig.manager.setActiveRemoteProxy(second)
        rig.bridgeController?.terminate(0)   // the bridge is gone, A's ssh is not
        try? await Task.sleep(for: .milliseconds(100))
        rig.manager.setActiveRemoteProxy(third)
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(rig.runner.startedCommandIDs.contains(third.tunnelCommandID!),
                       "the first tunnel still holds the port")
        firstTunnel.terminate(143)
        await sleepUntil({ rig.runner.startedCommandIDs.contains(third.tunnelCommandID!) })
        XCTAssertFalse(rig.runner.startedCommandIDs.contains(second.tunnelCommandID!))
    }

    /// Deselecting while a switch waits for the old pair: nothing starts afterwards.
    func testDeselectDuringASwitchStartsNothing() async throws {
        let rig = makeRig()
        rig.runner.autoTerminateOnStopCode = nil   // read at launch: the old pair takes its time to exit
        addAndSelect(rig)
        await rig.bringBothUp()
        rig.manager.addRemoteProxy(name: "vds2", destination: "user@vds2", localPort: 18889, socksPort: 1081)
        let second = try XCTUnwrap(rig.store.config.remoteProxies.first { $0.name == "vds2" })
        let tunnel = try XCTUnwrap(rig.tunnelController)
        rig.manager.setActiveRemoteProxy(second)
        rig.manager.setActiveRemoteProxy(nil)
        tunnel.terminate(143)
        rig.bridgeController?.terminate(0)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(rig.runner.startedCommandIDs.contains(second.tunnelCommandID!))
    }

    func testSelectingStartsTunnelAndBridge() async {
        let rig = makeRig()
        addAndSelect(rig)

        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 },
                         message: "expected both daemons to launch")

        let remote = rig.remote
        XCTAssertEqual(Set(rig.runner.startedCommandIDs),
                       Set([remote.tunnelCommandID!, RemoteProxy.bridgeDaemonID]))
        let bridgeCommand = rig.bridgeController?.command
        XCTAssertEqual(bridgeCommand?.command,
                       ProxyShare.builtInCommandPrefix + "/fake/proxy-bridge.json")
        XCTAssertEqual(bridgeCommand?.port, 18888)
        // The bridge config is on disk BEFORE the launch, with the SOCKS upstream in it.
        XCTAssertEqual(rig.bridgeConfig.contents?.contains(#""upstreamSocks":"127.0.0.1:1080""#), true)
        XCTAssertEqual(rig.bridgeConfig.contents?.contains(#""addr":":18888""#), true)
    }

    func testRoutingIsUnavailableUntilBothDaemonsAreUp() async {
        let rig = makeRig()
        addAndSelect(rig)
        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 },
                         message: "expected both daemons to launch")
        let flagged = Command(name: "claude", command: "claude", routeThroughProxy: true)

        XCTAssertEqual(rig.manager.routing(for: flagged), .unavailable,
                       "started-but-not-running daemons must not route")

        rig.tunnelController?.started(pid: 42)
        await yieldUntil {
            rig.processManager.states[rig.remote.tunnelCommandID!] == .daemonRunning
        }
        XCTAssertEqual(rig.manager.routing(for: flagged), .unavailable,
                       "the tunnel alone is not enough — the bridge is the endpoint")
    }

    func testRoutingRoutesThroughTheBridgeWhenBothAreUp() async {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()
        let flagged = Command(name: "claude", command: "claude", routeThroughProxy: true)

        guard case .routed(let env) = rig.manager.routing(for: flagged) else {
            return XCTFail("expected .routed, got \(rig.manager.routing(for: flagged))")
        }
        XCTAssertEqual(env["HTTPS_PROXY"], "http://127.0.0.1:18888")
        XCTAssertEqual(env["ALL_PROXY"], "http://127.0.0.1:18888")
    }

    func testEnvFileIsNetworkIndependentEvenWithoutLAN() async {
        // No LAN address at all — a remote proxy must still serve `dp`: loopback needs no LAN.
        let rig = makeRig(lanIP: nil)
        addAndSelect(rig)
        await rig.bringBothUp()

        await sleepUntil({ rig.envFile.contents != nil },
                         message: "proxy.env was never written for the remote proxy")
        XCTAssertEqual(rig.envFile.contents?.contains("DEVDECK_PROXY_URL=http://127.0.0.1:18888"), true)
        XCTAssertEqual(rig.envFile.contents?.contains("DEVDECK_PROXY_LAN=*"), true)
    }

    func testDeselectingStopsBothAndCleansUp() async {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()
        await sleepUntil({ rig.envFile.contents != nil },
                         message: "precondition: env file written while usable")

        rig.manager.setActiveRemoteProxy(nil)

        XCTAssertEqual(rig.tunnelController?.stopCount, 1)
        XCTAssertEqual(rig.bridgeController?.stopCount, 1)
        XCTAssertNil(rig.bridgeConfig.contents, "the bridge config must not outlive the selection")
        await sleepUntil({ rig.envFile.contents == nil },
                         message: "proxy.env must be removed when nothing is selected")
    }

    func testSelectingADiscoveredProxyStopsTheRemotePair() async {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()

        let discovered = DiscoveredProxy(name: "colleague-mac", host: "192.168.1.5", port: 9999,
                                         authRequired: false, exitIP: nil,
                                         proto: "http", schema: proxyTXTSchemaVersion)
        rig.manager.setActiveProxy(discovered)

        XCTAssertEqual(rig.tunnelController?.stopCount, 1)
        XCTAssertEqual(rig.bridgeController?.stopCount, 1)
        XCTAssertNil(rig.bridgeConfig.contents)
        XCTAssertNil(rig.store.config.settings.activeRemoteProxyID)
        XCTAssertEqual(rig.store.config.settings.activeProxyName, "colleague-mac")
    }

    // MARK: - Editing (the edit sheet reaches `applyRemoteProxyEdit`)

    func testApplyRemoteProxyEditRewritesTheTunnelWhenSafe() {
        let rig = makeRig()
        rig.manager.addRemoteProxy(name: "vds", destination: "user@old-vds",
                                   localPort: 18888, socksPort: 1080)
        var updated = rig.remote
        updated.name = "renamed"
        updated.socksPort = 2080
        let newCommand = RemoteProxy.tunnelCommandString(destination: "user@new-vds", socksPort: 2080)

        rig.manager.applyRemoteProxyEdit(updated, tunnelCommandUpdate: .rewrite(newCommand))

        XCTAssertEqual(rig.store.config.remoteProxies.first?.name, "renamed")
        XCTAssertEqual(rig.store.config.remoteProxies.first?.socksPort, 2080)
        XCTAssertEqual(rig.store.commandsByID[updated.tunnelCommandID!]?.command, newCommand)
        XCTAssertEqual(rig.store.commandsByID[updated.tunnelCommandID!]?.port, 2080,
                       "the occupied-port precheck and the watchdog's recheck key off Command.port, "
                       + "not the command string — it must move with a safe SOCKS-port rewrite")
    }

    func testApplyRemoteProxyEditLeavesAHandEditedTunnelCommandUntouched() {
        let rig = makeRig()
        rig.manager.addRemoteProxy(name: "vds", destination: "user@vds",
                                   localPort: 18888, socksPort: 1080)
        var tunnel = rig.store.commandsByID[rig.remote.tunnelCommandID!]!
        tunnel.command += " -o ServerAliveInterval=30"
        rig.store.upsert(tunnel)
        var updated = rig.remote
        updated.name = "renamed"
        updated.socksPort = 2080   // a port change the hand-edited command's real -D port may not match

        rig.manager.applyRemoteProxyEdit(updated, tunnelCommandUpdate: .handEdited)

        XCTAssertEqual(rig.store.config.remoteProxies.first?.name, "renamed",
                       "name/ports are saved regardless of the tunnel command's fate")
        XCTAssertEqual(rig.store.commandsByID[rig.remote.tunnelCommandID!]?.port, 1080,
                       "we don't know what port a hand-edited command actually uses — writing an "
                       + "assumed value would be worse than leaving Command.port as it was")
        XCTAssertEqual(rig.store.commandsByID[rig.remote.tunnelCommandID!]?.command, tunnel.command,
                       "a hand-edited tunnel command must never be silently overwritten")
    }

    func testApplyRemoteProxyEditOnAnActiveProxyRestartsWithTheNewCommandAlreadyPersisted() async {
        let rig = makeRig()
        addAndSelect(rig)
        await rig.bringBothUp()
        var updated = rig.remote
        updated.socksPort = 2080
        let newCommand = RemoteProxy.tunnelCommandString(destination: "user@vds", socksPort: 2080)

        rig.manager.applyRemoteProxyEdit(updated, tunnelCommandUpdate: .rewrite(newCommand))

        // Both the proxy and the tunnel command must be on disk before the relaunch, and the
        // relaunch itself must actually happen — a restart that reads stale state and never
        // re-runs would silently leave the tunnel dead.
        await sleepUntil({ rig.tunnelController?.command.command == newCommand },
                         message: "expected the tunnel to be relaunched with the edited command")
        XCTAssertEqual(rig.store.commandsByID[updated.tunnelCommandID!]?.command, newCommand)
        XCTAssertEqual(rig.store.config.remoteProxies.first?.socksPort, 2080)
    }

    func testStartBringsASelectedRemoteProxyUpOnLaunch() async {
        let rig = makeRig()
        addAndSelect(rig)
        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 }, message: "setup launch")
        // Simulate a fresh app session: same persisted config, new store + manager instances.
        let relaunched = makeRig()
        relaunched.store.start()   // the app loads the config before ProxyManager.start()

        relaunched.manager.start()

        await sleepUntil({ relaunched.runner.startedCommandIDs.count >= 2 },
                         message: "a selected remote proxy must come up at launch, like the share")
        XCTAssertTrue(relaunched.runner.startedCommandIDs.contains(RemoteProxy.bridgeDaemonID))
    }

    // MARK: - "Check" says why (Fix 3)

    func testCheckReportsBothDownBeforeEitherDaemonStarts() async {
        let rig = makeRig()
        addAndSelect(rig)
        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 },
                         message: "expected both daemons to launch")

        rig.manager.checkActiveProxy()

        XCTAssertEqual(rig.manager.clientCheck, .unavailable(L10n.proxyCheckUnavailableBothDown))
    }

    func testCheckReportsTunnelDownWhenOnlyTheBridgeIsUp() async {
        let rig = makeRig()
        addAndSelect(rig)
        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 },
                         message: "expected both daemons to launch")
        rig.bridgeController?.started(pid: nil)
        await yieldUntil { rig.processManager.states[RemoteProxy.bridgeDaemonID] == .daemonRunning }

        rig.manager.checkActiveProxy()

        XCTAssertEqual(rig.manager.clientCheck, .unavailable(L10n.proxyCheckUnavailableTunnelDown),
                       "the bug report: the bridge alone being up must not look identical to nothing at all")
    }

    func testCheckReportsBridgeDownWhenOnlyTheTunnelIsUp() async {
        let rig = makeRig()
        addAndSelect(rig)
        await sleepUntil({ rig.runner.startedCommandIDs.count >= 2 },
                         message: "expected both daemons to launch")
        rig.tunnelController?.started(pid: 42)
        await yieldUntil { rig.processManager.states[rig.remote.tunnelCommandID!] == .daemonRunning }

        rig.manager.checkActiveProxy()

        XCTAssertEqual(rig.manager.clientCheck, .unavailable(L10n.proxyCheckUnavailableBridgeDown))
    }

    func testCheckReportsTunnelMissingWhenTheLinkedCommandIsGone() {
        let rig = makeRig()
        rig.manager.addRemoteProxy(name: "vds", destination: "user@vds", localPort: 18888, socksPort: 1080)
        let remote = rig.remote
        rig.store.delete(commandID: remote.tunnelCommandID!)
        rig.manager.setActiveRemoteProxy(remote)   // startRemote() finds nothing to launch

        rig.manager.checkActiveProxy()

        XCTAssertEqual(rig.manager.clientCheck, .unavailable(L10n.proxyRemoteTunnelMissing))
    }

    func testCheckSucceedsOnceBothDaemonsAreUpEvenThoughItWasUnavailableBefore() async {
        let probe: @Sendable (String) -> String? = { _ in "1.2.3.4" }
        let store = CommandStore(configURL: url)
        let runner = FakeCommandRunner()
        let processManager = ProcessManager(runner: runner, notifier: FakeNotifier(),
                                           reaper: FakeDaemonReaper(), portInspector: FakePortInspector(),
                                           policy: Self.fastPolicy)
        let manager = ProxyManager(discovering: FakeProxyDiscovering(), advertiser: FakeProxyAdvertising(),
                                   credentials: FakeProxyCredentialStore(), lanIP: { "192.168.1.42" },
                                   gostPath: { _ in nil }, exitIPProbe: probe,
                                   exitIPRetryDelay: .milliseconds(1),
                                   envFile: FakePrivateFile(), shareConfigFile: FakePrivateFile(),
                                   bridgeConfigFile: FakePrivateFile(url: URL(fileURLWithPath: "/fake/proxy-bridge.json")))
        manager.store = store
        manager.processManager = processManager
        manager.addRemoteProxy(name: "vds", destination: "user@vds", localPort: 18888, socksPort: 1080)
        manager.setActiveRemoteProxy(store.config.remoteProxies[0])
        await sleepUntil({ runner.startedCommandIDs.count >= 2 }, message: "expected both daemons to launch")
        let tunnelID = store.config.remoteProxies[0].tunnelCommandID!

        manager.checkActiveProxy()
        XCTAssertEqual(manager.clientCheck, .unavailable(L10n.proxyCheckUnavailableBothDown))

        runner.controller(for: tunnelID)?.started(pid: 42)
        runner.controller(for: RemoteProxy.bridgeDaemonID)?.started(pid: nil)
        await yieldUntil {
            processManager.states[tunnelID] == .daemonRunning
                && processManager.states[RemoteProxy.bridgeDaemonID] == .daemonRunning
        }

        manager.checkActiveProxy()
        await sleepUntil { manager.clientCheck == .success("1.2.3.4") }
    }
}
