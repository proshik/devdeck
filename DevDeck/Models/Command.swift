import Foundation

/// A single dev command. Executed via `/bin/zsh -lc` (Stage 2).
/// `Codable` — stored in config.json; `Identifiable`/`Hashable` — for SwiftUI lists.
///
/// Decoding is resilient to manual edits: only `name` and `command` are required,
/// `id` is generated when absent, all other fields take default values.
/// `encode` is synthesized automatically (stable keys via `CodingKeys`).
///
/// Note: an entry added by hand without an `id` gets a NEW `id` on every
/// decode, until it is saved through the UI (at which point `id` is fixed in the file).
/// Therefore, for stable chain references, commands should be saved from the UI at least once.
struct Command: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var command: String
    var workingDirectory: String?
    var isDaemon: Bool
    var needsSudo: Bool
    var env: [String: String]
    /// GUI applications to quit before running and relaunch after (the "Free Memory" feature).
    var appsToQuit: [AppRef]
    /// Open in a dedicated Ghostty tab (for long-running processes with live output).
    var openInTerminal: Bool
    /// Daemon watchdog: restart automatically when the process dies without a user stop.
    var watchdogEnabled: Bool
    /// Local TCP port the daemon listens on (port-forward) — enables the occupied-port check.
    var port: Int?
    /// Route this command's traffic through the active LAN proxy (`HTTPS_PROXY` & co injected at launch).
    /// With no active proxy the run FAILS explicitly — never silently direct.
    var routeThroughProxy: Bool
    /// Ask for a working directory each time this command is launched from the deck, instead of
    /// storing one. Lets a single "claude" command serve every project. Direct runs only —
    /// a chain step has no UI to ask from and uses its own `workingDirectory`.
    var promptForDirectory: Bool
    /// When the command finishes in a terminal, hand the tab over to an interactive shell in the
    /// same directory instead of waiting for Enter and closing. For tools you re-run by hand, or
    /// when you want to poke around where the command ran.
    var keepTerminalOpen: Bool
    /// May be run, stopped and read from Shortcuts (App Intents). Off by default: a command is
    /// reachable from outside only when the user opts it in and turns automation on in Settings.
    var allowAutomation: Bool
    /// Watchdog restart limit; nil → the policy default (`restartDelays.count`). Proxy daemons
    /// raise it: their base schedule gives up in ~10 s, shorter than a network outage a tunnel
    /// should outlive.
    var maxWatchdogRestarts: Int?
    /// The command line as it was before the migration rewrote it; set by the migration only.
    /// Used solely to ADOPT a daemon that survived the app update — the surviving process was
    /// launched with the old string, which is what orphan matching has to find it by.
    var legacyCommandString: String?

    init(
        id: UUID = UUID(),
        name: String,
        command: String,
        workingDirectory: String? = nil,
        isDaemon: Bool = false,
        needsSudo: Bool = false,
        env: [String: String] = [:],
        appsToQuit: [AppRef] = [],
        openInTerminal: Bool = false,
        watchdogEnabled: Bool = false,
        port: Int? = nil,
        routeThroughProxy: Bool = false,
        promptForDirectory: Bool = false,
        keepTerminalOpen: Bool = false,
        allowAutomation: Bool = false,
        maxWatchdogRestarts: Int? = nil,
        legacyCommandString: String? = nil
    ) {
        self.id = id
        self.name = name
        self.command = command
        self.workingDirectory = workingDirectory
        self.isDaemon = isDaemon
        self.needsSudo = needsSudo
        self.env = env
        self.appsToQuit = appsToQuit
        self.openInTerminal = openInTerminal
        self.watchdogEnabled = watchdogEnabled
        self.port = port
        self.routeThroughProxy = routeThroughProxy
        self.promptForDirectory = promptForDirectory
        self.keepTerminalOpen = keepTerminalOpen
        self.allowAutomation = allowAutomation
        self.maxWatchdogRestarts = maxWatchdogRestarts
        self.legacyCommandString = legacyCommandString
    }

    enum CodingKeys: String, CodingKey {
        case id, name, command, workingDirectory, isDaemon, needsSudo, env, appsToQuit, openInTerminal,
             watchdogEnabled, port, routeThroughProxy, promptForDirectory, keepTerminalOpen,
             allowAutomation, maxWatchdogRestarts, legacyCommandString
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        command = try c.decode(String.self, forKey: .command)
        workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory)
        isDaemon = try c.decodeIfPresent(Bool.self, forKey: .isDaemon) ?? false
        needsSudo = try c.decodeIfPresent(Bool.self, forKey: .needsSudo) ?? false
        env = try c.decodeIfPresent([String: String].self, forKey: .env) ?? [:]
        appsToQuit = try c.decodeIfPresent([AppRef].self, forKey: .appsToQuit) ?? []
        openInTerminal = try c.decodeIfPresent(Bool.self, forKey: .openInTerminal) ?? false
        watchdogEnabled = try c.decodeIfPresent(Bool.self, forKey: .watchdogEnabled) ?? false
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        routeThroughProxy = try c.decodeIfPresent(Bool.self, forKey: .routeThroughProxy) ?? false
        promptForDirectory = try c.decodeIfPresent(Bool.self, forKey: .promptForDirectory) ?? false
        keepTerminalOpen = try c.decodeIfPresent(Bool.self, forKey: .keepTerminalOpen) ?? false
        allowAutomation = try c.decodeIfPresent(Bool.self, forKey: .allowAutomation) ?? false
        maxWatchdogRestarts = try c.decodeIfPresent(Int.self, forKey: .maxWatchdogRestarts)
        legacyCommandString = try c.decodeIfPresent(String.self, forKey: .legacyCommandString)
    }

    /// A copy bound to a directory chosen at launch time. `nil`/empty returns an unchanged copy so
    /// the caller doesn't branch. Never persisted — the stored command keeps its own value.
    func withWorkingDirectory(_ path: String?) -> Command {
        guard let path, !path.isEmpty else { return self }
        var copy = self
        copy.workingDirectory = path
        return copy
    }
}
