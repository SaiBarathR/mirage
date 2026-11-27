import AppKit
import Combine
import MirageCore

/// The menu bar item: connect displays, switch modes and toggle Keep Awake
/// without opening the window.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let environment: AppEnvironment
    private let openManager: (ManagerNavigation.Item?) -> Void
    private let openPreview: (UUID) -> Void
    private let quit: () -> Void
    private var cancellables: Set<AnyCancellable> = []

    init(environment: AppEnvironment, openManager: @escaping (ManagerNavigation.Item?) -> Void,
         openPreview: @escaping (UUID) -> Void, quit: @escaping () -> Void)
    {
        self.environment = environment
        self.openManager = openManager
        self.openPreview = openPreview
        self.quit = quit
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.toolTip = "Mirage"
        environment.manager.$connected.map { _ in () }
            .merge(with: environment.keepAwake.$decision.map { _ in () }, environment.manager.$scheduled.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateIcon() }
            .store(in: &cancellables)
        updateIcon()
    }

    private var manager: DisplayManager { environment.manager }

    private func updateIcon() {
        let count = manager.connectedCount
        item.button?.image = StatusIcon.image(connected: count > 0, keepingAwake: environment.keepAwake.decision.level != nil)
        item.button?.setAccessibilityLabel(count == 0 ? "Mirage, no virtual displays connected"
                                                      : "Mirage, \(count) virtual display\(count == 1 ? "" : "s") connected")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "Virtual Displays", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if manager.displays.isEmpty {
            let empty = NSMenuItem(title: "No displays yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            empty.indentationLevel = 1
            menu.addItem(empty)
        }
        for config in manager.displays {
            let active = manager.isActive(config.id)
            let row = ActionMenuItem(title: config.name) { [weak self] in
                guard let self else { return }
                if !active {
                    self.manager.connect(config.id)
                } else if self.environment.actions.confirmDisconnect(config.id) {
                    self.manager.disconnect(config.id)
                }
            }
            row.state = active ? .on : .off
            if manager.phase(config.id) == .connecting { row.state = .mixed }
            row.toolTip = active ? "Click to disconnect" : "Click to connect"
            row.isEnabled = manager.isSupported
            if let problem = manager.problems[config.id] { row.toolTip = problem }
            menu.addItem(row)

            if manager.phase(config.id) == .connected {
                menu.addItem(modesItem(for: config))
            }
        }

        menu.addItem(.separator())
        let newDisplay = NSMenuItem(title: "New Virtual Display", action: nil, keyEquivalent: "")
        newDisplay.submenu = presetsMenu()
        menu.addItem(newDisplay)

        menu.addItem(.separator())
        let decision = environment.keepAwake.decision
        let keepAwake = ActionMenuItem(title: "Prevent Display Sleep") { [weak self] in
            guard let self else { return }
            var settings = self.manager.keepAwake
            settings.enabled.toggle()
            self.manager.keepAwake = settings
        }
        keepAwake.state = manager.keepAwake.enabled ? .on : .off
        menu.addItem(keepAwake)
        if manager.keepAwake.enabled {
            let status = NSMenuItem(title: decision.headline, action: nil, keyEquivalent: "")
            status.isEnabled = false
            status.indentationLevel = 1
            menu.addItem(status)
        }

        menu.addItem(.separator())
        if let release = environment.updates.availableRelease {
            menu.addItem(ActionMenuItem(title: "Update Available: \(release.tagName.drop { $0 == "v" })…") { [weak self] in
                self?.environment.updates.openRelease()
            })
        }
        menu.addItem(ActionMenuItem(title: "Open Mirage…", keyEquivalent: ",") { [weak self] in self?.openManager(nil) })
        menu.addItem(ActionMenuItem(title: "Quit Mirage", keyEquivalent: "q") { [weak self] in self?.quit() })
    }

    private func modesItem(for config: DisplayConfig) -> NSMenuItem {
        let current = manager.currentMode(config.id)
        let item = NSMenuItem(title: current?.title ?? "Modes", action: nil, keyEquivalent: "")
        item.indentationLevel = 1
        let submenu = NSMenu()
        submenu.autoenablesItems = false

        let options = manager.modeOptions(config.id)
        // Group by "looks like" size so the list stays scannable.
        let hiDPI = options.filter(\.isHiDPI), lowRes = options.filter { !$0.isHiDPI }
        for (title, group) in [("HiDPI", hiDPI), ("1x", lowRes)] where !group.isEmpty {
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            submenu.addItem(header)
            for option in group {
                let modeItem = ActionMenuItem(title: option.title) { [weak self] in
                    self?.manager.setMode(option, for: config.id)
                }
                modeItem.state = option.isSameMode(as: current) ? .on : .off
                modeItem.indentationLevel = 1
                submenu.addItem(modeItem)
            }
        }
        submenu.addItem(.separator())
        submenu.addItem(ActionMenuItem(title: "Open Preview") { [weak self] in self?.openPreview(config.id) })
        submenu.addItem(ActionMenuItem(title: "Edit “\(config.name)”…") { [weak self] in
            self?.openManager(.display(config.id))
        })
        item.submenu = submenu
        return item
    }

    private func presetsMenu() -> NSMenu {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for category in PresetCategory.allCases {
            let header = NSMenuItem(title: category.rawValue, action: nil, keyEquivalent: "")
            header.isEnabled = false
            submenu.addItem(header)
            for preset in Presets.presets(in: category) {
                let presetItem = ActionMenuItem(title: preset.menuTitle + (preset.hiDPI ? " · HiDPI" : "")) { [weak self] in
                    guard let self else { return }
                    let id = self.manager.add(preset: preset)
                    self.manager.connect(id)
                    self.openManager(.display(id))
                }
                presetItem.indentationLevel = 1
                submenu.addItem(presetItem)
            }
        }
        submenu.addItem(.separator())
        submenu.addItem(ActionMenuItem(title: "Custom…") { [weak self] in
            guard let self else { return }
            self.openManager(.display(self.manager.add(DisplayConfig(name: "Virtual Display"))))
        })
        return submenu
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}

/// The menu bar glyph: a monitor whose screen is dashed when nothing is
/// connected and filled when a virtual display is up.
enum StatusIcon {
    static func image(connected: Bool, keepingAwake: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let screen = NSRect(x: 2.5, y: 4.5, width: 15, height: 10)
            let outline = NSBezierPath(roundedRect: screen, xRadius: 1.8, yRadius: 1.8)
            outline.lineWidth = 1.4
            if !connected { outline.setLineDash([2.2, 1.6], count: 2, phase: 0) }
            outline.stroke()
            if connected {
                NSBezierPath(roundedRect: screen.insetBy(dx: 2.4, dy: 2.4), xRadius: 0.6, yRadius: 0.6).fill()
            }
            // Stand.
            let stand = NSBezierPath()
            stand.move(to: NSPoint(x: 10, y: 4.5))
            stand.line(to: NSPoint(x: 10, y: 2))
            stand.move(to: NSPoint(x: 6.5, y: 1.4))
            stand.line(to: NSPoint(x: 13.5, y: 1.4))
            stand.lineWidth = 1.4
            stand.lineCapStyle = .round
            stand.stroke()
            if keepingAwake {
                // A small dot in the corner says Keep Awake is holding. Cut
                // a gap around it so it reads apart from the outline.
                let dot = NSRect(x: 15.2, y: 11.2, width: 4.6, height: 4.6)
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.3, dy: -1.3)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
