import Foundation

/// A client-side proxy reached over an SSH tunnel to a VDS — the "no second Mac" egress.
///
/// Nothing runs on the VDS beyond `sshd`: the Mac holds `ssh -N -D 127.0.0.1:<socksPort>` (the
/// tunnel command, a regular visible deck command this struct only references) and a local
/// **bridge** — the built-in engine with a SOCKS upstream — that presents the tunnel as plain
/// `http://127.0.0.1:<localPort>` to every existing consumer (env injection, `dp`, the browser
/// button, the check probe).
///
/// No auth by design: the entry point is loopback, authentication is the ssh key.
/// Decoding is resilient: every key falls back to its default.
struct RemoteProxy: Codable, Equatable, Identifiable {
    var id: UUID
    /// What the proxy list shows; independent of Bonjour names.
    var name: String
    /// The bridge's HTTP port on this Mac.
    var localPort: Int
    /// `ssh -D`'s SOCKS port on this Mac.
    var socksPort: Int
    /// The ssh daemon command created for (or assigned to) this proxy. nil → permanently
    /// unusable until re-linked (the editor shows which command is missing).
    var tunnelCommandID: UUID?

    init(id: UUID = UUID(), name: String = "", localPort: Int = 18888, socksPort: Int = 1080,
         tunnelCommandID: UUID? = nil) {
        self.id = id
        self.name = name
        self.localPort = localPort
        self.socksPort = socksPort
        self.tunnelCommandID = tunnelCommandID
    }

    enum CodingKeys: String, CodingKey {
        case id, name, localPort, socksPort, tunnelCommandID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        localPort = try c.decodeIfPresent(Int.self, forKey: .localPort) ?? 18888
        socksPort = try c.decodeIfPresent(Int.self, forKey: .socksPort) ?? 1080
        tunnelCommandID = try c.decodeIfPresent(UUID.self, forKey: .tunnelCommandID)
    }

    /// Stable id for the synthetic bridge daemon — same reasoning as `ProxyShare.daemonID`.
    static let bridgeDaemonID = UUID(uuidString: "6057D9E0-0000-4000-8000-000000000002")!

    /// Watchdog restart budget for the proxy daemons. The base policy (2s, 3s, 5s) gives up in
    /// ~10 s — shorter than a Wi-Fi outage or a slow VPN reconnect, so a tunnel that outlived the
    /// outage would stay dead until a manual restart. 12 attempts stretch the tail, by one
    /// formula: **give-up ≈ 280 s of pauses (2+3+5 s + 9 × 30 s) + 12 × L**, where L is one
    /// attempt's lifetime — ≈5 minutes when attempts die instantly (connection refused, L≈0),
    /// ≈14–20 minutes when each attempt connects and then black-holes (L≈45–75 s), ≈23–28
    /// minutes in a pathological connect phase (L≈90–115 s) — after which the usual give-up
    /// notification fires.
    static let tunnelWatchdogRestarts = 12

    /// The tunnel command line as generated before keepalives existed. Migration anchor: only a
    /// command matching this EXACT shape is auto-upgraded. The `(?!-)` guard requires a bare
    /// destination after the port — the legacy template's shape. Anything starting with a dash
    /// (the current generated options, or a user's own `-o …`/`-J …`) does not match, so user
    /// edits survive and a re-apply can never duplicate the options.
    static let legacyTunnelCommandPattern = /^ssh -N -D 127\.0\.0\.1:(\d+) (?!-)(.+)$/

    /// Upgrade a pre-keepalive tunnel command to the current shape. Returns nil unless the command
    /// is byte-for-byte the old generated template (so user edits survive) AND its SOCKS port
    /// matches this proxy's — a mismatch means the command belongs to some other setup.
    ///
    /// The migration is conservative: it starts from a COPY of the input and touches only the
    /// command line, the watchdog limit WHEN THE USER HAS NOT SET ONE (a raised or lowered
    /// budget is the user's own choice — it survives) and the `legacyCommandString` alias the
    /// adopter probes — everything the user customized (env, working directory, the watchdog
    /// toggle, …) is kept as-is. Pure and static so the store can apply it during decode and
    /// tests can exercise it directly.
    func migrateLegacyTunnelCommand(_ command: Command) -> Command? {
        guard let match = command.command.firstMatch(of: Self.legacyTunnelCommandPattern),
              Int(match.1) == socksPort else { return nil }
        var migrated = command
        migrated.command = makeTunnelCommand(destination: String(match.2)).command
        if migrated.maxWatchdogRestarts == nil {
            migrated.maxWatchdogRestarts = Self.tunnelWatchdogRestarts
        }
        migrated.legacyCommandString = command.command
        return migrated
    }

    /// Where the generated bridge config lives — beside `gost.json`, same 0600 discipline.
    static var bridgeConfigURL: URL {
        PrivateFile.applicationSupportDirectory.appendingPathComponent("proxy-bridge.json")
    }

    /// The ssh tunnel as a REGULAR deck command — created once by the add flow, then owned and
    /// editable by the user like any other daemon (`-J jumphost`, options — their business).
    /// `-N` (no remote command) + `-D` (dynamic SOCKS on loopback): the VDS needs nothing but sshd.
    ///
    /// Keepalives are the fix for the silent death: when the network drops or the Mac sleeps,
    /// the tunnel's TCP dies without a FIN, ssh hangs alive forever and the watchdog (which only
    /// sees process death) never fires. `ServerAliveInterval=15` × `CountMax=3` makes ssh notice
    /// the dead peer itself and exit within ~45 s — handing the death to the watchdog, which then
    /// restarts the tunnel. `ExitOnForwardFailure` stops ssh from idling on when `-D` cannot bind,
    /// and `ConnectTimeout` bounds each (re)connect attempt instead of the default TCP timeout.
    /// Options must precede `destination` — that is ssh's argument order.
    ///
    /// A fresh id on every call — this is a factory for the creation flow, not a stable mapping;
    /// the link that persists is `tunnelCommandID`.
    func makeTunnelCommand(destination: String) -> Command {
        Command(
            name: L10n.proxyTunnelCommandName(name),
            command: Self.tunnelCommandString(destination: destination, socksPort: socksPort),
            isDaemon: true,
            watchdogEnabled: true,
            port: socksPort,
            maxWatchdogRestarts: Self.tunnelWatchdogRestarts
        )
    }

    /// The generated shape of the tunnel command's `command` string — the single source both
    /// `makeTunnelCommand` and `TunnelCommandUpdate` build from and check against, so the
    /// generator and the "was this hand-edited?" parser can never drift apart.
    ///
    /// Keepalives are the fix for the silent death: when the network drops or the Mac sleeps,
    /// the tunnel's TCP dies without a FIN, ssh hangs alive forever and the watchdog (which only
    /// sees process death) never fires. `ServerAliveInterval=15` × `CountMax=3` makes ssh notice
    /// the dead peer itself and exit within ~45 s — handing the death to the watchdog, which then
    /// restarts the tunnel. `ExitOnForwardFailure` stops ssh from idling on when `-D` cannot bind,
    /// and `ConnectTimeout` bounds each (re)connect attempt instead of the default TCP timeout.
    /// Options must precede `destination` — that is ssh's argument order.
    static func tunnelCommandString(destination: String, socksPort: Int) -> String {
        "ssh -N -D 127.0.0.1:\(socksPort)"
            + " -o ServerAliveInterval=15 -o ServerAliveCountMax=3"
            + " -o ExitOnForwardFailure=yes -o ConnectTimeout=10 \(destination)"
    }

    /// Recover the destination a tunnel command was generated from — how the edit sheet prefills
    /// its destination field. nil when `command` does not start with the expected prefix at
    /// `socksPort`: the command was edited by hand beyond the destination suffix (a jump host, an
    /// identity file, reordered flags…), or predates this field, and can't be parsed reliably.
    /// A command generated before the keepalive options joined the prefix also stops matching —
    /// exactly why the loader migrates it (`migrateLegacyTunnelCommand`).
    ///
    /// Definitional boundary, not a bug: everything after the fixed prefix is folded into
    /// "destination", flags included. A flag placed BEFORE or BETWEEN the fixed tokens breaks the
    /// prefix match above and is correctly seen as hand-edited (`nil`); a flag appended AFTER a
    /// pristine destination — `… root@host -o ServerAliveInterval=30` — has no such marker and
    /// parses right along with it into the destination field. The full string is visible there
    /// before the user ever touches it, so this is not silent; it only becomes lossy if the field is
    /// retyped without preserving that tail, which is what the field's hint text now says outright
    /// rather than leaving the user to discover it.
    static func parsedDestination(fromTunnelCommand command: String, socksPort: Int) -> String? {
        let prefix = tunnelCommandString(destination: "", socksPort: socksPort)
        guard command.hasPrefix(prefix) else { return nil }
        return String(command.dropFirst(prefix.count))
    }

    /// The synthetic bridge daemon: the built-in engine with a SOCKS upstream, expressed through
    /// the SAME marker command as the share's listener — `RoutingCommandRunner` needs no new case.
    func bridgeCommand(configPath: String) -> Command {
        Command(
            id: Self.bridgeDaemonID,
            name: L10n.proxyBridgeDaemonName,
            command: ProxyShare.builtInCommandPrefix + configPath,
            isDaemon: true,
            watchdogEnabled: true,
            port: localPort,
            maxWatchdogRestarts: Self.tunnelWatchdogRestarts
        )
    }
}
