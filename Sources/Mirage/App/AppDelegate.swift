import AppKit
import MirageCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var environment: AppEnvironment!
    private var statusItem: StatusItemController?
    private var managerWindow: ManagerWindowController?
    private var previews: [UUID: PreviewWindowController] = [:]
    private var quitConfirmed = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if activateRunningCopy() {
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)

        let store = ConfigStore.defaultStore()
        let loaded = store.load()
        let configuration: MirageConfiguration
        var recoveredBackup: URL?
        switch loaded {
        case .loaded(let value), .fresh(let value): configuration = value
        case .recovered(let value, let backup):
            configuration = value
            recoveredBackup = backup
        }

        let manager = DisplayManager(store: store, configuration: configuration)
        // Write the file back once, normalised: fields filled in from
        // defaults (an identity in particular) must stay the same next launch,
        // or macOS would see a new display every time.
        manager.saveNow()
        let actions = AppActions()
        environment = AppEnvironment(
            manager: manager,
            keepAwake: KeepAwakeController(manager: manager),
            login: LaunchAtLogin(),
            navigation: ManagerNavigation(),
            actions: actions,
            updates: UpdateChecker()
        )
        actions.openPreview = { [weak self] id in self?.openPreview(id) }
        actions.betterDisplayConfigs = { BetterDisplaySource.configs() }
        actions.confirmDisconnect = { [weak self] id in self?.confirmRemoval(id, deleting: false) ?? true }
        actions.confirmDelete = { [weak self] id in self?.confirmRemoval(id, deleting: true) ?? true }

        NSApp.mainMenu = MainMenu.make(openManager: { [weak self] in self?.showManager(nil) },
                                       quit: { [weak self] in self?.confirmQuit() })
        statusItem = StatusItemController(
            environment: environment,
            openManager: { [weak self] item in self?.showManager(item) },
            openPreview: { [weak self] id in self?.openPreview(id) },
            quit: { [weak self] in self?.confirmQuit() }
        )

        manager.connectAtLaunch()
        environment.updates.start()

        if !configuration.hasLaunchedBefore || manager.displays.isEmpty {
            manager.markLaunched()
            showManager(manager.displays.first.map { .display($0.id) })
        }
        if let recoveredBackup {
            showManager(nil)
            let alert = NSAlert()
            alert.messageText = "Mirage couldn't read its settings"
            alert.informativeText = "The file was moved to \(recoveredBackup.path) and Mirage started with no displays."
            alert.runModal()
        } else if case .recovered(_, nil) = loaded {
            showManager(nil)
            let alert = NSAlert()
            alert.messageText = "Mirage couldn't read its settings"
            alert.informativeText = "It couldn't move the file aside either, so it left \(store.fileURL.path) untouched and won't save changes this session."
            alert.runModal()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showManager(nil)
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Logging out or restarting must never be held up; only Mirage's own
        // Quit commands ask first (see confirmQuit).
        .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard let environment else { return }
        environment.keepAwake.release()
        environment.manager.disconnectAll()
        environment.manager.saveNow()
    }

    private func showManager(_ item: ManagerNavigation.Item?) {
        if managerWindow == nil {
            managerWindow = ManagerWindowController(environment: environment)
        }
        environment.login.refresh()
        managerWindow?.show(selecting: item ?? environment.navigation.selection
            ?? environment.manager.displays.first.map { .display($0.id) })
    }

    private func openPreview(_ id: UUID) {
        guard let displayID = environment.manager.displayID(for: id),
              let config = environment.manager.config(id) else { return }
        if let existing = previews[id] {
            if existing.displayID == displayID {
                existing.showWindow(nil)
                NSApp.activate(ignoringOtherApps: true)
                return
            }
            // The display reconnected under a new ID; the old window would
            // show a frozen frame.
            existing.close()
            previews[id] = nil
        }
        let controller = PreviewWindowController(configID: id, displayID: displayID, name: config.name)
        controller.onClose = { [weak self] in
            self?.previews[id] = nil
            if self?.managerWindow?.window?.isVisible != true, self?.previews.isEmpty == true {
                NSApp.setActivationPolicy(.accessory)
            }
        }
        previews[id] = controller
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        controller.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Deleting always asks. Disconnecting asks only when this display is the
    /// only screen: on a closed-lid or remote Mac that would leave nothing
    /// to see.
    private func confirmRemoval(_ id: UUID, deleting: Bool) -> Bool {
        let manager = environment.manager
        let onlyScreen = manager.isOnlyScreen(id)
        guard deleting || onlyScreen else { return true }
        let name = manager.config(id)?.name ?? "this display"
        let alert = NSAlert()
        alert.messageText = deleting ? "Delete “\(name)”?" : "Disconnect “\(name)”?"
        var details: [String] = []
        if onlyScreen {
            details.append("It's the only screen this Mac is showing. If you're connected remotely, you'll lose the picture until a display comes back.")
        } else if deleting, manager.isConnected(id) {
            details.append("It disconnects first, and its windows move to another display.")
        }
        if deleting { details.append("Its settings are removed. This can't be undone.") }
        alert.informativeText = details.joined(separator: " ")
        alert.alertStyle = onlyScreen ? .critical : .warning
        alert.addButton(withTitle: deleting ? "Delete" : "Disconnect")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Quitting removes every virtual display, which can leave a closed-lid
    /// or remote Mac with no screen, so say so first.
    func confirmQuit() {
        let count = environment?.manager.connectedCount ?? 0
        guard count > 0 else {
            NSApp.terminate(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Quit Mirage?"
        alert.informativeText = count == 1
            ? "The connected virtual display disappears when Mirage quits, and its windows move to your other displays."
            : "The \(count) connected virtual displays disappear when Mirage quits, and their windows move to your other displays."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }

    /// If Mirage is already running, bring that copy forward instead of
    /// starting a second one with its own displays.
    private func activateRunningCopy() -> Bool {
        // A build run straight from .build has no bundle ID; still look for
        // the installed app so two copies never drive the same displays.
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.saibarath.mirage"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard let other = others.first else { return false }
        other.activate()
        return true
    }
}

/// Reads BetterDisplay's preferences straight from its defaults domain.
enum BetterDisplaySource {
    static func configs() -> [DisplayConfig] {
        let domain = BetterDisplayImport.defaultsDomain as CFString
        guard let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String],
              !keys.isEmpty,
              let values = CFPreferencesCopyMultiple(keys as CFArray, domain, kCFPreferencesCurrentUser,
                                                     kCFPreferencesAnyHost) as? [String: Any]
        else { return [] }
        return BetterDisplayImport.configs(fromPreferences: values)
    }
}
