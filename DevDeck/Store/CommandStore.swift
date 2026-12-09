import Foundation
import Observation

/// Source of truth for commands and chains. `@Observable` + `@MainActor`:
/// the popover and the main window read one consistent state and update in sync.
///
/// Invariants:
/// - `config` always holds the LAST VALID configuration; a broken file does not overwrite it.
/// - `error` is non-nil when the file on disk can't be read/parsed → the UI shows a banner;
///   it is cleared by the next successful `reload`.
/// - Suppressing the reaction to our own write relies on an Equatable comparison
///   (our `save` writes exactly the in-memory `config` → the echo decodes to an equal value → no-op),
///   so correctness does not depend on timing.
@MainActor
@Observable
final class CommandStore {
    private(set) var config: Config = .empty
    private(set) var error: String?
    /// The file exists but does not decode — most likely a hand edit in progress. While it is,
    /// nothing from the UI is written over it: the edit is the user's data (stage 9).
    private(set) var isFileDamaged = false

    @ObservationIgnored private let configURL: URL
    @ObservationIgnored private let defaultConfigData: Data?
    @ObservationIgnored private var watcher: FileWatcher?

    init(configURL: URL = CommandStore.defaultConfigURL, defaultConfigData: Data? = nil) {
        self.configURL = configURL
        self.defaultConfigData = defaultConfigData
    }

    /// Commands by id — for running chains (`ProcessManager.run(chain, commands:)`).
    var commandsByID: [UUID: Command] { config.commandsByID }

    /// `~/Library/Application Support/DevDeck/config.json`.
    nonisolated static var defaultConfigURL: URL {
        PrivateFile.applicationSupportDirectory.appendingPathComponent("config.json")
    }

    /// Full start: first launch (copy the default) → load → watch. Idempotent w.r.t. the file.
    ///
    /// The permissions pass runs on every launch rather than only on creation, because installs
    /// made before it shipped have a 0755 directory and a 0644 config — and config.json is a
    /// complete description of what this user runs and where, readable by every other account on
    /// the Mac. A save would fix it too, but only for users who happen to save.
    func start() {
        installDefaultConfigIfNeeded()
        try? ensureDirectoryExists()
        PrivateFile.restrict(configURL)
        reload()
        startWatching()
    }

    func stop() {
        watcher?.stop()
        watcher = nil
    }

    /// Re-read the file. Entry point for the watcher and a manual "refresh".
    /// Returns `true` if the state actually changed (to suppress a redundant publish).
    @discardableResult
    func reload() -> Bool {
        do {
            let data = try Data(contentsOf: configURL)
            isFileDamaged = true
            let decoded = try ConfigCodec.decode(data)
            isFileDamaged = false
            error = nil
            // In-memory migration of pre-keepalive tunnel commands: the file is NOT rewritten
            // here (the next natural save persists it), and re-applying is idempotent — an
            // already-migrated command no longer matches the legacy template. The log rides on
            // the state change below, so re-reading the still-old file doesn't re-log it.
            var migrated = decoded
            var migratedNames: [String] = []
            migrated.commands = decoded.commands.map { command -> Command in
                guard let proxy = decoded.remoteProxies.first(where: { $0.tunnelCommandID == command.id }),
                      let upgraded = proxy.migrateLegacyTunnelCommand(command) else { return command }
                migratedNames.append(command.name)
                return upgraded
            }
            guard migrated != config else { return false }
            for name in migratedNames {
                DiagnosticLog.shared.log(
                    "Migrated legacy ssh tunnel command \"\(name)\" (keepalives + watchdog limit)")
            }
            config = migrated
            DiagnosticLog.shared.log("Config loaded: \(config.commands.count) commands, \(config.chains.count) chains")
            return true
        } catch {
            let described = Self.describe(error)
            if self.error != described {   // don't spam while the file is flapping/half-written
                DiagnosticLog.shared.log("Config read error: \(described)", level: .error)
            }
            self.error = described
            return false
        }
    }

    /// Atomically save the config (temp + rename) and update the in-memory state.
    ///
    /// `.atomic` is kept — a torn config file is a worse failure than a brief permissions window,
    /// and unlike `proxy.env` this file holds no password. The rename lands a fresh inode at the
    /// default 0644, so the mode is reapplied right after every write.
    func save(_ newConfig: Config) throws {
        let data = try ConfigCodec.encode(newConfig)
        try ensureDirectoryExists()
        try data.write(to: configURL, options: .atomic)
        PrivateFile.restrict(configURL)
        config = newConfig
        error = nil
        isFileDamaged = false
    }

    // MARK: mutations from the UI (Stage 4)

    /// Add or update a command (by id) and save atomically.
    func upsert(_ command: Command) {
        var updated = config
        if let index = updated.commands.firstIndex(where: { $0.id == command.id }) {
            updated.commands[index] = command
        } else {
            updated.commands.append(command)
        }
        persist(updated)
    }

    /// Delete a command and remove its id from all chains.
    func delete(commandID: UUID) {
        var updated = config
        updated.commands.removeAll { $0.id == commandID }
        for index in updated.chains.indices {
            updated.chains[index].commandIDs.removeAll { $0 == commandID }
        }
        persist(updated)
    }

    /// Add or update a chain (by id) and save atomically.
    func upsert(_ chain: Chain) {
        var updated = config
        if let index = updated.chains.firstIndex(where: { $0.id == chain.id }) {
            updated.chains[index] = chain
        } else {
            updated.chains.append(chain)
        }
        persist(updated)
    }

    func delete(chainID: UUID) {
        var updated = config
        updated.chains.removeAll { $0.id == chainID }
        persist(updated)
    }

    /// Duplicate a command: a copy with a fresh id and the next free `(copy)` name, inserted
    /// directly after the original so it lands next to it in the sidebar section too (the sections
    /// are filters over this one array, and the copy keeps `isDaemon`).
    ///
    /// Returns the copy's id so the caller can select it. `nil` means the original is gone —
    /// an external edit to config.json between opening the context menu and clicking it.
    @discardableResult
    func duplicate(commandID: UUID) -> UUID? {
        guard let index = config.commands.firstIndex(where: { $0.id == commandID }) else { return nil }
        var copy = config.commands[index]
        copy.id = UUID()
        copy.name = DuplicateNaming.nextName(
            base: config.commands[index].name,
            marker: L10n.copyMarker,
            knownMarkers: L10n.copyMarkers,
            existing: Set(config.commands.map(\.name))
        )
        var updated = config
        updated.commands.insert(copy, at: index + 1)
        persist(updated)
        return copy.id
    }

    /// Duplicate a chain. Shallow: the copy references the same commands — `commandIDs` is carried
    /// over untouched, and no command is duplicated along with it.
    @discardableResult
    func duplicate(chainID: UUID) -> UUID? {
        guard let index = config.chains.firstIndex(where: { $0.id == chainID }) else { return nil }
        var copy = config.chains[index]
        copy.id = UUID()
        copy.name = DuplicateNaming.nextName(
            base: config.chains[index].name,
            marker: L10n.copyMarker,
            knownMarkers: L10n.copyMarkers,
            existing: Set(config.chains.map(\.name))
        )
        var updated = config
        updated.chains.insert(copy, at: index + 1)
        persist(updated)
        return copy.id
    }

    /// Reorder a subset of commands (daemons or regular) by sidebar drag-and-drop.
    /// Indices are in the coordinates of the section's filtered list; positions of the OTHER
    /// kind of command in the combined array don't change (stable for manual JSON edits).
    func moveCommands(_ source: IndexSet, to destination: Int, daemons: Bool) {
        var subset = config.commands.filter { $0.isDaemon == daemons }
        subset.move(fromOffsets: source, toOffset: destination)
        var iterator = subset.makeIterator()
        var updated = config
        updated.commands = config.commands.map { $0.isDaemon == daemons ? iterator.next()! : $0 }
        guard updated != config else { return }
        persist(updated)
    }

    /// Reorder chains by sidebar drag-and-drop.
    func moveChains(_ source: IndexSet, to destination: Int) {
        var updated = config
        updated.chains.move(fromOffsets: source, toOffset: destination)
        guard updated != config else { return }
        persist(updated)
    }

    /// Toggle the per-daemon watchdog flag (the shield button in the popover) and save atomically.
    func setWatchdog(_ enabled: Bool, forCommand id: UUID) {
        guard let index = config.commands.firstIndex(where: { $0.id == id }),
              config.commands[index].watchdogEnabled != enabled else { return }
        var updated = config
        updated.commands[index].watchdogEnabled = enabled
        persist(updated)
    }

    /// Toggle the Shortcuts automation master switch and save atomically.
    func setAutomationEnabled(_ on: Bool) {
        guard config.settings.automationEnabled != on else { return }
        var updated = config
        updated.settings.automationEnabled = on
        persist(updated)
    }

    /// Toggle `DevDeck automation proxy …` and save atomically.
    func setAutomationProxyEnabled(_ on: Bool) {
        guard config.settings.automationProxyEnabled != on else { return }
        var updated = config
        updated.settings.automationProxyEnabled = on
        persist(updated)
    }

    /// Toggle `DevDeck automation awake …` and save atomically.
    func setAutomationAwakeEnabled(_ on: Bool) {
        guard config.settings.automationAwakeEnabled != on else { return }
        var updated = config
        updated.settings.automationAwakeEnabled = on
        persist(updated)
    }

    /// Toggle the VM memory-monitoring flag and save atomically.
    func setVMMonitoring(_ on: Bool) {
        guard config.settings.vmMemoryMonitoring != on else { return }
        var updated = config
        updated.settings.vmMemoryMonitoring = on
        persist(updated)
    }

    func setClaudeTabsRestore(_ on: Bool) {
        guard config.settings.claudeTabsRestore != on else { return }
        var updated = config
        updated.settings.claudeTabsRestore = on
        persist(updated)
    }

    func setMinikubeMonitoring(_ on: Bool) {
        guard config.settings.minikubeMemoryMonitoring != on else { return }
        var updated = config
        updated.settings.minikubeMemoryMonitoring = on
        persist(updated)
    }

    func setHostMonitoring(_ on: Bool) {
        guard config.settings.hostMemoryMonitoring != on else { return }
        var updated = config
        updated.settings.hostMemoryMonitoring = on
        persist(updated)
    }

    func setBatteryMonitoring(_ on: Bool) {
        guard config.settings.batteryMonitoring != on else { return }
        var updated = config
        updated.settings.batteryMonitoring = on
        persist(updated)
    }

    func setGlobalHotkey(_ on: Bool) {
        guard config.settings.globalHotkeyEnabled != on else { return }
        var updated = config
        updated.settings.globalHotkeyEnabled = on
        persist(updated)
    }

    func setAutoUpdate(_ on: Bool) {
        guard config.settings.autoUpdateEnabled != on else { return }
        var updated = config
        updated.settings.autoUpdateEnabled = on
        persist(updated)
    }

    func setClusterHealth(_ on: Bool) {
        guard config.settings.clusterHealthMonitoring != on else { return }
        var updated = config
        updated.settings.clusterHealthMonitoring = on
        persist(updated)
    }

    func setContainerEngine(_ preference: EnginePreference) {
        guard config.settings.containerEngine != preference else { return }
        var updated = config
        updated.settings.containerEngine = preference
        persist(updated)
    }

    // MARK: proxy manager

    /// Host side: share this machine's proxy on the LAN.
    func setProxyShareEnabled(_ on: Bool) {
        guard config.settings.proxyShareEnabled != on else { return }
        var updated = config
        updated.settings.proxyShareEnabled = on
        persist(updated)
    }

    /// Client side: browse the LAN for announced proxies.
    func setProxyDiscoveryEnabled(_ on: Bool) {
        guard config.settings.proxyDiscoveryEnabled != on else { return }
        var updated = config
        updated.settings.proxyDiscoveryEnabled = on
        persist(updated)
    }

    /// Pick the active proxy by its Bonjour name (nil — none). The username is persisted next to it;
    /// the password stays in the Keychain. Choosing a discovered proxy deselects a remote one —
    /// exactly one selection kind is ever set.
    func setActiveProxy(name: String?, username: String? = nil) {
        guard config.settings.activeProxyName != name
                || config.settings.activeProxyUsername != username
                || (name != nil && config.settings.activeRemoteProxyID != nil) else { return }
        var updated = config
        updated.settings.activeProxyName = name
        updated.settings.activeProxyUsername = username
        if name == nil {
            // The endpoint belongs to the choice — keeping it would let a stale address
            // resurrect a proxy the user deselected.
            updated.settings.activeProxyHost = nil
            updated.settings.activeProxyPort = nil
            updated.settings.activeProxyAuthRequired = false
            updated.settings.activeProxyLANPrefix = nil
        } else {
            updated.settings.activeRemoteProxyID = nil
        }
        persist(updated)
    }

    /// Pick the active remote (SSH) proxy (nil — none). The mirror of `setActiveProxy`: a non-nil
    /// choice clears the discovered selection AND its endpoint cache — a remote choice must not
    /// leave a stale LAN address around to resurrect later.
    func setActiveRemoteProxy(id: UUID?) {
        guard config.settings.activeRemoteProxyID != id else { return }
        var updated = config
        updated.settings.activeRemoteProxyID = id
        if id != nil {
            updated.settings.activeProxyName = nil
            updated.settings.activeProxyUsername = nil
            updated.settings.activeProxyHost = nil
            updated.settings.activeProxyPort = nil
            updated.settings.activeProxyAuthRequired = false
            updated.settings.activeProxyLANPrefix = nil
        }
        persist(updated)
    }

    /// Save a remote proxy (insert or replace by id).
    func upsertRemoteProxy(_ proxy: RemoteProxy) {
        var updated = config
        if let index = updated.remoteProxies.firstIndex(where: { $0.id == proxy.id }) {
            guard updated.remoteProxies[index] != proxy else { return }
            updated.remoteProxies[index] = proxy
        } else {
            updated.remoteProxies.append(proxy)
        }
        persist(updated)
    }

    /// Delete a remote proxy; the selection cannot outlive the entry it points at.
    func deleteRemoteProxy(id: UUID) {
        guard config.remoteProxies.contains(where: { $0.id == id }) else { return }
        var updated = config
        updated.remoteProxies.removeAll { $0.id == id }
        if updated.settings.activeRemoteProxyID == id {
            updated.settings.activeRemoteProxyID = nil
        }
        persist(updated)
    }

    /// Remember where the active proxy was last reachable, so it survives Bonjour going quiet.
    /// `lanPrefix` is the /24 of THIS machine's LAN at that moment: the address is only usable back
    /// on the same network, so the scope travels with it.
    /// Guarded: this is called on every browse update, and an unguarded write would hit the disk
    /// several times a second.
    func rememberActiveProxyEndpoint(host: String, port: Int, authRequired: Bool, lanPrefix: String?) {
        guard config.settings.activeProxyHost != host
                || config.settings.activeProxyPort != port
                || config.settings.activeProxyAuthRequired != authRequired
                || config.settings.activeProxyLANPrefix != lanPrefix else { return }
        var updated = config
        updated.settings.activeProxyHost = host
        updated.settings.activeProxyPort = port
        updated.settings.activeProxyAuthRequired = authRequired
        updated.settings.activeProxyLANPrefix = lanPrefix
        persist(updated)
    }

    /// Save the host-side share config (port / auth / username / service name).
    func upsertProxyShare(_ share: ProxyShare) {
        guard config.proxy != share else { return }
        var updated = config
        updated.proxy = share
        persist(updated)
    }

    func updateMonitoring(_ mutation: (inout MonitoringSettings) -> Void) {
        var updated = config
        mutation(&updated.settings.monitoring)
        guard updated != config else { return }
        persist(updated)
    }

    func updateDisplays(_ mutation: (inout DisplayBrightnessSettings) -> Void) {
        var updated = config
        mutation(&updated.settings.displays)
        guard updated != config else { return }
        persist(updated)
    }

    func updateClipboard(_ mutation: (inout ClipboardSettings) -> Void) {
        var updated = config
        mutation(&updated.settings.clipboard)
        guard updated != config else { return }
        persist(updated)
    }

    /// Mutates layout only. Process and data-collection settings are deliberately untouched.
    func updatePanel(_ mutation: (inout PanelConfiguration) -> Void) {
        var updated = config
        mutation(&updated.panel)
        updated.panel = updated.panel.normalized()
        guard updated != config else { return }
        persist(updated)
    }

    /// Save; a write failure goes into `error` (the UI shows a banner) instead of throwing out.
    private func persist(_ newConfig: Config) {
        guard !isFileDamaged else {
            let reason = error ?? ""
            if !reason.contains(L10n.configChangesNotSaved) {
                error = reason.isEmpty ? L10n.configChangesNotSaved : reason + " " + L10n.configChangesNotSaved
            }
            DiagnosticLog.shared.log("Config change from UI not saved: config.json does not decode", level: .warn)
            return
        }
        do {
            try save(newConfig)
            DiagnosticLog.shared.log("Config saved from UI: \(newConfig.commands.count) commands, \(newConfig.chains.count) chains")
        } catch {
            self.error = Self.describe(error)
            DiagnosticLog.shared.log("Config save error: \(self.error ?? "")", level: .error)
        }
    }

    // MARK: private

    private func installDefaultConfigIfNeeded() {
        guard !FileManager.default.fileExists(atPath: configURL.path) else { return }
        try? ensureDirectoryExists()
        // No bundled default → write an empty valid config so the file always exists.
        // encode(.empty) effectively never fails; in the impossible failure case we just skip creating it.
        guard let data = defaultConfigData ?? (try? ConfigCodec.encode(.empty)) else { return }
        try? data.write(to: configURL, options: .atomic)
        PrivateFile.restrict(configURL)
        DiagnosticLog.shared.log("First launch: wrote the starter config (\(defaultConfigData != nil ? "bundled examples" : "empty"))")
    }

    private func ensureDirectoryExists() throws {
        try PrivateFile.makeDirectory(at: configURL.deletingLastPathComponent())
    }

    private func startWatching() {
        let watcher = FileWatcher(fileURL: configURL) { [weak self] in
            self?.reload()
        }
        self.watcher = watcher
        watcher.start()
    }

    private static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else {
            return (error as NSError).localizedDescription
        }
        switch decoding {
        case .dataCorrupted(let ctx):
            return L10n.brokenJSON(ctx.debugDescription)
        case .keyNotFound(let key, let ctx):
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            let at = path.isEmpty ? "" : " (\(path))"
            return L10n.missingField(key.stringValue, at)
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx):
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            let location = path.isEmpty ? L10n.atFileRoot : L10n.atPath(path)
            return L10n.wrongType(location, ctx.debugDescription)
        @unknown default:
            return decoding.localizedDescription
        }
    }
}
