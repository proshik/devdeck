import AppKit
import Observation
import SwiftUI

/// Tray icon + popover control panel. Replaces the temporary menu from Stage 0.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let manager: ProcessManager
    private let store: CommandStore
    private let engine: EngineModel
    private let appModel: AppModel
    private let monitoring: DeckMonitoringModel
    private let clipboard: ClipboardModel
    private let monitoringReader = UUID()
    private var appearanceBinding: PopoverAppearanceBinding?
    private var engineTimer: Timer?

    /// Mini ⇄ pinned to the glyph's bottom-left corner: an active proxy is in play. Dimmed, not
    /// hidden, when the proxy is selected but not live — "selected but down" is a state worth
    /// seeing, unlike "no proxy at all".
    private let proxyView: NSImageView = {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 9, height: 9))
        view.image = TrayIcon.proxyGlyph()
        // A template image is a mask — the color comes from the HOST, and unlike NSButton a
        // plain NSImageView does not tint it on its own. .labelColor is dynamic, so the ⇄
        // follows the menu bar appearance (light/dark) like the glyph under it.
        view.contentTintColor = .labelColor
        view.isHidden = true
        return view
    }()

    private let proxyManager: ProxyManager

    init(store: CommandStore, manager: ProcessManager, appModel: AppModel,
         updateController: UpdateController, proxyManager: ProxyManager, claudeTabs: ClaudeTabsModel,
         energy: EnergyModel, engine: EngineModel, awake: AwakeModel, monitoring: DeckMonitoringModel,
         clipboard: ClipboardModel? = nil, brightness: DisplayBrightnessModel? = nil,
         recovery: RecoveryModel? = nil,
         popover suppliedPopover: NSPopover? = nil) {
        let popover = suppliedPopover ?? NSPopover()
        self.manager = manager
        self.store = store
        self.engine = engine
        self.appModel = appModel
        self.monitoring = monitoring
        self.clipboard = clipboard ?? ClipboardModel()
        self.proxyManager = proxyManager
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = popover
        super.init()

        appModel.dismissPanel = { [weak self] in self?.popover.performClose(nil) }

        popover.behavior = .transient
        popover.delegate = self
        let hosting = NSHostingController(
            rootView: PopoverView()
                .environment(store)
                .environment(manager)
                .environment(appModel)
                .environment(updateController)
                .environment(proxyManager)
                .environment(claudeTabs)
                .environment(energy)
                .environment(engine)
                .environment(awake)
                .environment(monitoring)
                .environment(self.clipboard)
                .environment(brightness ?? DisplayBrightnessModel())
                .environment(recovery)
                .defaultAppStorage(AppRuntime.preferences)
        )
        popover.contentViewController = hosting
        appearanceBinding = PopoverAppearanceBinding(popover)

        if let button = statusItem.button {
            button.toolTip = AppRuntime.isIsolated ? L10n.deckDevelopmentTitle : "DevDeck"
            button.image = TrayIcon.image()   // always template → stays light/adaptive on a dark menu bar
            button.image?.accessibilityDescription = "DevDeck"
            button.action = #selector(togglePopover)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            // The ⇄ is pinned to the glyph box's bottom-left corner via constraints, so it
            // resolves at layout time (button.bounds isn't final yet during init) and follows
            // the glyph if its size ever changes.
            let p = proxyView.frame.width
            let half = TrayIcon.glyphSize / 2
            proxyView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(proxyView)
            NSLayoutConstraint.activate([
                proxyView.widthAnchor.constraint(equalToConstant: p),
                proxyView.heightAnchor.constraint(equalToConstant: p),
                proxyView.leadingAnchor.constraint(equalTo: button.centerXAnchor, constant: -half),
                proxyView.bottomAnchor.constraint(equalTo: button.centerYAnchor, constant: half),
            ])
        }

        observeProxyState()

        // Engine detection is subprocess-free and feeds the panel labels and probe gates; it adds
        // no status marks of its own to the icon (decision 2026-11-21) — the ⇄ above is the only
        // overlay, and it reports the proxy, not the engine.
        engineTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.engine.refresh()
                self.statusItem.button?.image?.accessibilityDescription =
                    L10n.trayAccessibility(engineName: self.engine.activeName, running: self.engine.isActiveRunning)
            }
        }
    }

    /// Public entry point for the global hotkey.
    func toggle() { togglePanel(focusPicker: true) }

    func popoverWillShow(_ notification: Notification) {
        appModel.panelSection = store.config.panel.openingSection ?? .environment
        monitoring.begin(monitoringReader)
    }
    func popoverDidClose(_ notification: Notification) { monitoring.end(monitoringReader) }

    /// Re-arm an observation of the active proxy — the same `withObservationTracking` pattern
    /// `ProxyManager.observeSettings` uses. Reading `activeProxy?.isLive` inside the block tracks
    /// everything the indicator depends on at once: the store's selection settings, the discovered
    /// list and the remote daemons' run states are all `@Observable`, so any of them re-fires.
    /// Cannot recurse: the refresh only touches the overlay view, never observed state.
    private func observeProxyState() {
        withObservationTracking { [proxyManager] in
            _ = proxyManager.activeProxy?.isLive
        } onChange: { [weak self] in
            // onChange fires BEFORE the value is applied — read it back on the next main-actor hop.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshProxyIndicator()
                self.observeProxyState()
            }
        }
        // Tracking only fires on FUTURE mutations — sync the view to the state as it already
        // stands (e.g. a proxy that died while the app was closed). Reading observed state here
        // is safe: the refresh mutates nothing observable, so it cannot re-trigger onChange.
        refreshProxyIndicator()
    }

    private func refreshProxyIndicator() {
        switch TrayIcon.proxyIndicatorState(isLive: proxyManager.activeProxy?.isLive) {
        case .hidden:
            proxyView.isHidden = true
        case .live:
            proxyView.isHidden = false
            proxyView.alphaValue = 1
        case .dim:
            proxyView.isHidden = false
            proxyView.alphaValue = 0.4
        }
    }

    @objc private func togglePopover() {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control),
           let button = statusItem.button {
            popover.performClose(nil)
            let menu = NSMenu()
            let quit = NSMenuItem(title: L10n.quit, action: #selector(quitFromMenu), keyEquivalent: "q")
            quit.target = self
            menu.addItem(quit)
            NSMenu.popUpContextMenu(menu, with: event, for: button)
            return
        }
        togglePanel(focusPicker: false)
    }

    @objc private func quitFromMenu() {
        // With live daemons the application delegate supplies the Kill / Keep / Cancel dialog.
        guard !manager.hasLiveDaemons() else {
            NSApp.terminate(nil)
            return
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = L10n.quitConfirmTitle
        alert.informativeText = L10n.quitConfirmMessage
        alert.addButton(withTitle: L10n.quitButton)
        alert.addButton(withTitle: L10n.cancel)
        if alert.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    private func togglePanel(focusPicker: Bool) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            clipboard.capturePasteTarget()
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                ?? button.window?.screen ?? NSScreen.main
            appModel.panelContentHeightLimit = min(560, max(120, (screen?.visibleFrame.height ?? 800) - 160))
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if let window = popover.contentViewController?.view.window {
                window.makeKey()
                // Mouse opening starts without an automatic focus ring. Tab navigation and
                // opening with the global hotkey retain the native keyboard focus indication.
                if !focusPicker { window.makeFirstResponder(nil) }
            }
        }
    }
}
