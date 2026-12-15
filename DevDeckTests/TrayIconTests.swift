import XCTest
@testable import DevDeck

/// No interfaces — the tray test's monitoring model never probes for real.
private struct TrayTestNetworkProbe: NetworkInterfaceProbing {
    func sample() -> [NetworkInterfaceSample]? { [] }
}

final class TrayIconTests: XCTestCase {    func testAccessibilityNamesTheEngineAndItsState() {
        XCTAssertEqual(L10n.trayAccessibility(engineName: nil, running: false), "DevDeck")
        XCTAssertTrue(L10n.trayAccessibility(engineName: "colima", running: true).contains("colima"))
        XCTAssertNotEqual(L10n.trayAccessibility(engineName: "colima", running: true),
                          L10n.trayAccessibility(engineName: "colima", running: false))
    }

    func testProxyIndicatorStateMapping() {
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: nil), .hidden)
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: true), .live)
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: false), .dim)
    }

    func testProxyGlyphIsTemplate() {
        XCTAssertTrue(TrayIcon.proxyGlyph().isTemplate,
                      "template → the host view's tint follows the menu bar appearance")
    }

    func testProxyIndicatorApplicationDrivesTheOverlayView() {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 9, height: 9))

        TrayIcon.applyProxyIndicator(.hidden, to: view)
        XCTAssertTrue(view.isHidden)
        XCTAssertEqual(view.alphaValue, 0)

        TrayIcon.applyProxyIndicator(.live, to: view)
        XCTAssertFalse(view.isHidden)
        XCTAssertEqual(view.alphaValue, 1)

        TrayIcon.applyProxyIndicator(.dim, to: view)
        XCTAssertFalse(view.isHidden)
        XCTAssertEqual(view.alphaValue, 0.4, accuracy: 0.001)

        XCTAssertEqual(view.contentTintColor, .labelColor,
                       "the tint is part of the wiring — without it a template ⇄ stays black")
    }

    // MARK: - controller-level wiring

    /// The tray's whole indicator path: a proxy live BEFORE init → the primary refresh shows
    /// it; later mutations re-fire the observation and the overlay follows. Deleting either
    /// refresh call (the init-time one or the observation's) must turn this red.
    @MainActor
    func testControllerIndicatorShowsAndTracksTheActiveProxy() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DevDeckTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommandStore(configURL: directory.appendingPathComponent("config.json"))
        let runner = FakeCommandRunner()
        let processManager = ProcessManager(runner: runner, notifier: FakeNotifier(),
                                            reaper: FakeDaemonReaper(),
                                            portInspector: FakePortInspector(),
                                            policy: SupervisionPolicy(
                                                restartDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)],
                                                stabilityWindow: .milliseconds(150),
                                                adoptedPollInterval: .milliseconds(30),
                                                portFreePollInterval: .milliseconds(10),
                                                portFreeTimeout: .milliseconds(100)))
        let proxy = ProxyManager(discovering: FakeProxyDiscovering(), advertiser: FakeProxyAdvertising(),
                                 credentials: FakeProxyCredentialStore())
        proxy.store = store
        proxy.processManager = processManager
        proxy.addRemoteProxy(name: "vds", destination: "user@vds", localPort: 18888, socksPort: 1080)
        let tunnelID = try XCTUnwrap(store.config.remoteProxies[0].tunnelCommandID)
        proxy.setActiveRemoteProxy(store.config.remoteProxies[0])
        await sleepUntil({ runner.startedCommandIDs.count >= 2 },
                         message: "tunnel and bridge were not both launched")
        runner.controller(for: tunnelID)?.started(pid: 42)
        runner.controller(for: RemoteProxy.bridgeDaemonID)?.started(pid: nil)
        await yieldUntil { proxy.activeProxy?.isLive == true }
        processManager.disarmWatchdog(tunnelID)   // keep the death below from scheduling restarts

        // The controller inits AFTER the proxy is live: the init-time refresh must show it.
        let controller = MenuBarController(
            store: store, manager: processManager, appModel: AppModel(),
            updateController: UpdateController(), proxyManager: proxy,
            claudeTabs: ClaudeTabsModel(defaults: AppRuntime.preferences),
            energy: EnergyModel(batteryProbe: FakeBatteryProbe(), energyProbe: FakeProcessEnergyProbe(),
                                observer: FakePowerSourceObserver()),
            engine: EngineModel(candidates: []),
            awake: AwakeModel(manager: processManager, hasJournal: { false }),
            monitoring: DeckMonitoringModel(
                network: NetworkMonitoringModel(probe: TrayTestNetworkProbe(), routes: StaticNetworkRouteProbe()),
                interval: .milliseconds(20), refresh: {}, refreshHeavy: {}))
        defer { withExtendedLifetime(controller) {} }
        XCTAssertFalse(controller.proxyView.isHidden)
        XCTAssertEqual(controller.proxyView.alphaValue, 1)

        // The tunnel dies → the observation re-fires → "selected but down" (dim).
        runner.controller(for: tunnelID)?.terminate(1)
        await yieldUntil { controller.proxyView.alphaValue < 1 }
        XCTAssertEqual(controller.proxyView.alphaValue, 0.4, accuracy: 0.001)
        XCTAssertFalse(controller.proxyView.isHidden)

        // Deselect → no proxy at all → hidden.
        proxy.setActiveRemoteProxy(nil)
        await yieldUntil { controller.proxyView.isHidden }
        XCTAssertEqual(controller.proxyView.alphaValue, 0)
    }
}