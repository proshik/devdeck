import XCTest
@testable import DevDeck

/// Tunnel resilience: keepalive options in the generated ssh command, the raised watchdog
/// restart budget on the proxy daemons, and the in-memory migration of pre-keepalive tunnel
/// commands. All pure mappings — no processes, no network, no real config paths.
final class ProxyTunnelResilienceTests: XCTestCase {

    private static let keepaliveOptions =
        "-o ServerAliveInterval=15 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes -o ConnectTimeout=10"

    // MARK: - The generated tunnel command

    func testTunnelCommandCarriesKeepalivesBeforeDestination() {
        let command = RemoteProxy(name: "vds", socksPort: 1080)
            .makeTunnelCommand(destination: "root@host")

        XCTAssertEqual(command.command,
                       "ssh -N -D 127.0.0.1:1080 \(Self.keepaliveOptions) root@host")
        XCTAssertTrue(command.command.hasSuffix(" root@host"),
                      "ssh options must precede the destination — that is its argument order")
        for option in ["ServerAliveInterval=15", "ServerAliveCountMax=3",
                       "ExitOnForwardFailure=yes", "ConnectTimeout=10"] {
            XCTAssertTrue(command.command.contains("-o \(option)"), "missing \(option)")
        }
    }

    func testTunnelCommandCarriesTheRaisedWatchdogBudget() {
        let command = RemoteProxy(name: "vds").makeTunnelCommand(destination: "root@host")
        XCTAssertEqual(command.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts)
    }

    func testBridgeCommandCarriesTheRaisedWatchdogBudget() {
        let command = RemoteProxy(name: "vds").bridgeCommand(configPath: "/fake/proxy-bridge.json")
        XCTAssertEqual(command.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts)
    }

    func testShareDaemonCarriesTheRaisedWatchdogBudget() throws {
        let command = try XCTUnwrap(ProxyShare().toCommand(gostPath: nil, configPath: "/c"))
        XCTAssertEqual(command.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts)
    }

    // MARK: - Legacy tunnel command migration

    func testLegacyTunnelCommandMigratesToKeepalives() throws {
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let legacy = Command(id: UUID(), name: "Tunnel vds",
                             command: "ssh -N -D 127.0.0.1:1080 root@host")

        let migrated = try XCTUnwrap(remote.migrateLegacyTunnelCommand(legacy))

        XCTAssertEqual(migrated.id, legacy.id, "the link tunnelCommandID holds must survive")
        XCTAssertEqual(migrated.name, legacy.name, "a user rename must survive")
        XCTAssertEqual(migrated.command,
                       "ssh -N -D 127.0.0.1:1080 \(Self.keepaliveOptions) root@host")
        XCTAssertEqual(migrated.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts)
        XCTAssertEqual(migrated.legacyCommandString, legacy.command,
                       "the adopter needs the pre-migration line to find the surviving process")
    }

    func testMigrationPreservesUserFields() throws {
        // The migration is conservative: everything but the line, the watchdog limit and the
        // adoption alias stays exactly as the user configured it.
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let legacy = Command(id: UUID(), name: "Tunnel vds",
                             command: "ssh -N -D 127.0.0.1:1080 root@host",
                             workingDirectory: "/Users/x/work",
                             isDaemon: true,
                             env: ["SSH_AUTH_SOCK": "/custom/agent.sock"],
                             watchdogEnabled: false,
                             port: 1080,
                             routeThroughProxy: true,
                             keepTerminalOpen: true)

        let migrated = try XCTUnwrap(remote.migrateLegacyTunnelCommand(legacy))

        XCTAssertEqual(migrated.env, ["SSH_AUTH_SOCK": "/custom/agent.sock"])
        XCTAssertEqual(migrated.workingDirectory, "/Users/x/work")
        XCTAssertFalse(migrated.watchdogEnabled, "a user-disabled watchdog stays disabled")
        XCTAssertTrue(migrated.routeThroughProxy)
        XCTAssertTrue(migrated.keepTerminalOpen)
        XCTAssertEqual(migrated.port, 1080)
        XCTAssertEqual(migrated.command,
                       "ssh -N -D 127.0.0.1:1080 \(Self.keepaliveOptions) root@host")
        XCTAssertEqual(migrated.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts,
                       "no user-set budget — the migration grants the tunnel budget")
        XCTAssertEqual(migrated.legacyCommandString, legacy.command)
    }

    func testMigrationKeepsAUserSetWatchdogBudget() throws {
        // A user who raised (or lowered) the budget made that choice deliberately: the
        // migration grants the tunnel budget only when none was set.
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let legacy = Command(id: UUID(), name: "Tunnel vds",
                             command: "ssh -N -D 127.0.0.1:1080 root@host",
                             isDaemon: true, watchdogEnabled: true, port: 1080,
                             maxWatchdogRestarts: 5)

        let migrated = try XCTUnwrap(remote.migrateLegacyTunnelCommand(legacy))

        XCTAssertEqual(migrated.maxWatchdogRestarts, 5, "the user's own budget survives")
        XCTAssertEqual(migrated.command,
                       "ssh -N -D 127.0.0.1:1080 \(Self.keepaliveOptions) root@host")
    }

    func testAlreadyMigratedCommandIsLeftAlone() {
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let current = remote.makeTunnelCommand(destination: "root@host")

        XCTAssertNil(remote.migrateLegacyTunnelCommand(current),
                     "re-applying the migration must be idempotent")
    }

    func testUserCustomizedCommandIsLeftAlone() {
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let customized = [
            "ssh -N -D 127.0.0.1:1080 -J jump root@host",                      // jumphost
            "ssh -N -D 127.0.0.1:1080 -o ConnectTimeout=5 root@host",          // own option
            "ssh -p 2222 -N -D 127.0.0.1:1080 root@host",                      // own flag up front
        ]
        for command in customized.map({ Command(name: "t", command: $0) }) {
            XCTAssertNil(remote.migrateLegacyTunnelCommand(command), "must not touch: \(command.command)")
        }
    }

    func testCommandWhosePortDiffersFromSocksPortIsLeftAlone() {
        let remote = RemoteProxy(name: "vds", socksPort: 1080)
        let other = Command(name: "t", command: "ssh -N -D 127.0.0.1:9999 root@host")

        XCTAssertNil(remote.migrateLegacyTunnelCommand(other),
                     "a matching shape on a foreign port is somebody else's tunnel")
    }

    // MARK: - Decoding resilience

    func testCommandWithoutTheNewFieldsDecodeToNil() throws {
        // A config written by an older DevDeck carries neither new field — it must decode.
        let json = #"{"name": "pf", "command": "kubectl port-forward svc/x 8080:80"}"#
        let command = try JSONDecoder().decode(Command.self, from: Data(json.utf8))
        XCTAssertNil(command.maxWatchdogRestarts)
        XCTAssertNil(command.legacyCommandString)
    }

    func testMaxWatchdogRestartsRoundTrips() throws {
        let command = Command(name: "tunnel", command: "ssh …", maxWatchdogRestarts: 12)
        let data = try JSONEncoder().encode(command)
        let back = try JSONDecoder().decode(Command.self, from: data)
        XCTAssertEqual(back.maxWatchdogRestarts, 12)
    }
}

/// The store applies the tunnel migration on reload: in memory only, logged once, idempotent.
@MainActor
final class CommandStoreTunnelMigrationTests: XCTestCase {

    private var dir: URL!
    private var configURL: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DevDeckTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        configURL = dir.appendingPathComponent("config.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func writeConfig(commands: [Command], remoteProxies: [RemoteProxy]) throws {
        var config = Config()
        config.commands = commands
        config.remoteProxies = remoteProxies
        try ConfigCodec.encode(config).write(to: configURL, options: .atomic)
    }

    private func legacySetup() -> (RemoteProxy, Command) {
        var remote = RemoteProxy(name: "vds", socksPort: 1080)
        let legacy = Command(id: UUID(), name: "Tunnel vds",
                             command: "ssh -N -D 127.0.0.1:1080 root@host",
                             isDaemon: true, watchdogEnabled: true, port: 1080)
        remote.tunnelCommandID = legacy.id
        return (remote, legacy)
    }

    func testReloadMigratesLegacyTunnelCommandInMemory() throws {
        let (remote, legacy) = legacySetup()
        try writeConfig(commands: [legacy], remoteProxies: [remote])
        let store = CommandStore(configURL: configURL)

        XCTAssertTrue(store.reload())

        let migrated = try XCTUnwrap(store.config.commands.first)
        XCTAssertEqual(migrated.id, legacy.id)
        XCTAssertEqual(migrated.command,
                       "ssh -N -D 127.0.0.1:1080 -o ServerAliveInterval=15 -o ServerAliveCountMax=3"
                           + " -o ExitOnForwardFailure=yes -o ConnectTimeout=10 root@host")
        XCTAssertEqual(migrated.maxWatchdogRestarts, RemoteProxy.tunnelWatchdogRestarts)
        XCTAssertEqual(migrated.legacyCommandString, legacy.command)

        // The file is NOT rewritten — the migration is in-memory until the next natural save.
        let raw = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertFalse(raw.contains("ServerAliveInterval"))

        // Re-reading the still-old file changes nothing (the in-memory state is already migrated).
        XCTAssertFalse(store.reload())
    }

    func testReloadLeavesAUserEditedTunnelCommandAlone() throws {
        let (remote, legacy) = legacySetup()
        let edited = Command(id: legacy.id, name: legacy.name,
                             command: "ssh -N -D 127.0.0.1:1080 -J jump root@host",
                             isDaemon: true, watchdogEnabled: true, port: 1080)
        try writeConfig(commands: [edited], remoteProxies: [remote])
        let store = CommandStore(configURL: configURL)

        _ = store.reload()

        XCTAssertEqual(store.config.commands.first?.command, edited.command,
                       "user options must survive a reload untouched")
        XCTAssertNil(store.config.commands.first?.maxWatchdogRestarts)
    }
}
