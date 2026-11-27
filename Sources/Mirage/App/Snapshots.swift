import AppKit
import MirageCore
import SwiftUI

/// `Mirage --render-ui <dir>`: draws the real window offscreen with demo
/// data, in light and dark. Screen capture needs a permission a build from
/// the command line can't get; drawing our own views doesn't.
@MainActor
enum Snapshots {
    final class SnapshotWindow: NSWindow {
        // Let the window be taller than the screen, so long forms render whole.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    static func run(directory: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let studio = DisplayConfig(name: "Studio", resolution: Resolution(width: 1920, height: 1080), hiDPI: true,
                                   refreshRate: 60, additionalRefreshRates: [120, 30],
                                   additionalResolutions: [Resolution(width: 2560, height: 1080)])
        var studioApplied = studio
        studioApplied.refreshRate = 120
        studioApplied.additionalRefreshRates = [60, 30]
        let stream = DisplayConfig(
            name: "Stream 4K with a deliberately long name that must truncate",
            resolution: Resolution(width: 3840, height: 2160), hiDPI: false,
            colorGamut: .custom, connectAtLaunch: false,
            mirror: MirrorSetting(kind: .targetMirrorsThis, targetUUID: "BUILTIN", targetName: "Built-in Retina Display")
        )
        let portrait = DisplayConfig(name: "Portrait", resolution: Resolution(width: 1080, height: 1920), hiDPI: true)
        var broken = DisplayConfig(name: "Broken", resolution: Resolution(width: 200, height: 9000), hiDPI: true)
        broken.diagonalInches = 0

        let configuration = MirageConfiguration(displays: [studio, stream, portrait, broken], hasLaunchedBefore: true)
        let environment = makeEnvironment(configuration)
        let manager = environment.manager
        manager.previewConnect(studio.id, applied: studioApplied)
        manager.previewConnect(portrait.id)
        manager.previewProblem(portrait.id, "Connected, but macOS didn't offer 1080 × 1920 at 60 Hz.")
        manager.previewSystemDisplays([
            SystemDisplay(id: 1, uuid: "BUILTIN", name: "Built-in Retina Display", isBuiltIn: true, isMain: true,
                          isMirage: false, bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117),
                          pixelSize: Resolution(width: 3456, height: 2234), mirrorsDisplay: 0),
            SystemDisplay(id: 9, uuid: "STUDIO", name: "Studio", isBuiltIn: false, isMain: false, isMirage: true,
                          bounds: CGRect(x: 1728, y: 0, width: 1920, height: 1080),
                          pixelSize: Resolution(width: 3840, height: 2160), mirrorsDisplay: 0),
        ])
        environment.keepAwake.reevaluate()

        let empty = makeEnvironment(MirageConfiguration(hasLaunchedBefore: true))

        // Clean data for the README: no warnings, no test-only names.
        let docsStudio = DisplayConfig(name: "Studio", resolution: Resolution(width: 1920, height: 1080), hiDPI: true,
                                       refreshRate: 60, additionalRefreshRates: [120])
        let docsStream = DisplayConfig(name: "Stream 4K", resolution: Resolution(width: 3840, height: 2160),
                                       hiDPI: false, connectAtLaunch: false)
        let docsPortrait = DisplayConfig(name: "Portrait", resolution: Resolution(width: 1080, height: 1920), hiDPI: true)
        let docs = makeEnvironment(MirageConfiguration(displays: [docsStudio, docsStream, docsPortrait],
                                                       hasLaunchedBefore: true, dismissedLoginHint: true))
        docs.manager.previewConnect(docsStudio.id)
        docs.manager.previewConnect(docsPortrait.id)
        docs.keepAwake.reevaluate()

        let tall: CGFloat = 2700
        let scenarios: [(name: String, environment: AppEnvironment, selection: ManagerNavigation.Item?, size: NSSize, setup: () -> Void)] = [
            ("studio", environment, .display(studio.id), ManagerWindowController.contentSize, {}),
            ("studio-tall", environment, .display(studio.id), NSSize(width: 940, height: tall), {}),
            ("stream-tall", environment, .display(stream.id), NSSize(width: 940, height: tall), {}),
            ("portrait-tall", environment, .display(portrait.id), NSSize(width: 940, height: tall), {}),
            ("broken-tall", environment, .display(broken.id), NSSize(width: 940, height: tall), {}),
            ("studio-minimum", environment, .display(studio.id), ManagerWindowController.minimumSize, {}),
            ("keep-awake", environment, .keepAwake, NSSize(width: 940, height: 1000), {
                var settings = manager.keepAwake
                settings.scope = .chosenDisplays
                manager.keepAwake = settings
                environment.keepAwake.reevaluate()
            }),
            ("keep-awake-off", environment, .keepAwake, ManagerWindowController.contentSize, {
                var settings = manager.keepAwake
                settings.enabled = false
                settings.scope = .anyDisplay
                manager.keepAwake = settings
                environment.keepAwake.reevaluate()
            }),
            ("general", environment, .general, NSSize(width: 940, height: 760), {}),
            ("welcome", empty, nil, ManagerWindowController.contentSize, {}),
            ("welcome-minimum", empty, nil, ManagerWindowController.minimumSize, {}),
            ("docs-studio", docs, .display(docsStudio.id), ManagerWindowController.contentSize, {}),
            ("docs-keep-awake", docs, .keepAwake, ManagerWindowController.contentSize, {}),
        ]

        for (suffix, appearanceName) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let appearance = NSAppearance(named: appearanceName)
            app.appearance = appearance
            // Reset between appearances.
            var settings = manager.keepAwake
            settings.enabled = true
            settings.scope = .anyDisplay
            manager.keepAwake = settings
            environment.keepAwake.reevaluate()
            for scenario in scenarios {
                scenario.setup()
                scenario.environment.navigation.selection = scenario.selection
                let window = SnapshotWindow(contentRect: NSRect(origin: .zero, size: scenario.size),
                                            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                            backing: .buffered, defer: false)
                window.title = "Mirage"
                window.toolbarStyle = .unified
                window.appearance = appearance
                let hosting = NSHostingController(rootView: scenario.environment.wrap(ManagerView()))
                hosting.sizingOptions = []
                hosting.view.frame = NSRect(origin: .zero, size: scenario.size)
                window.contentViewController = hosting
                capture(window, to: directory.appendingPathComponent("\(scenario.name)-\(suffix).png"))
                window.close()
            }
            renderStatusIcons(to: directory, suffix: suffix, appearance: appearance)
        }
        app.appearance = nil
        print("Rendered to \(directory.path)")
        exit(0)
    }

    static func makeEnvironment(_ configuration: MirageConfiguration, store: ConfigStore? = nil) -> AppEnvironment {
        let store = store ?? ConfigStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("mirage-snapshots-\(UUID().uuidString)/configuration.json"))
        let manager = DisplayManager(store: store, configuration: configuration, isPreview: true)
        let actions = AppActions()
        actions.betterDisplayConfigs = {
            [DisplayConfig(name: "Virtual 16:9", resolution: Resolution(width: 1920, height: 1080))]
        }
        // A throwaway defaults suite, and the checker is never started, so
        // renders make no network requests.
        let updates = UpdateChecker(defaults: UserDefaults(suiteName: "mirage-snapshots-\(UUID().uuidString)")!,
                                    currentVersion: "0.1.0")
        return AppEnvironment(manager: manager, keepAwake: KeepAwakeController(manager: manager, dryRun: true),
                              login: LaunchAtLogin(), navigation: ManagerNavigation(), actions: actions,
                              updates: updates)
    }

    static func capture(_ window: NSWindow, to url: URL) {
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.alphaValue = 0
        window.orderFrontRegardless()
        for _ in 0..<8 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        let rect = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.orderOut(nil)
    }

    /// The menu bar glyphs at 8x, on the menu bar's own colors.
    private static func renderStatusIcons(to directory: URL, suffix: String, appearance: NSAppearance?) {
        let states: [(String, Bool, Bool)] = [("idle", false, false), ("connected", true, false), ("awake", true, true)]
        let scale: CGFloat = 8
        let cell = NSSize(width: 20 * scale, height: 16 * scale)
        let canvas = NSImage(size: NSSize(width: cell.width * CGFloat(states.count) + 40 * CGFloat(states.count + 1), height: cell.height + 80))
        canvas.lockFocus()
        let dark = appearance?.isDark == true
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSRect(origin: .zero, size: canvas.size).fill()
        for (index, state) in states.enumerated() {
            let icon = StatusIcon.image(connected: state.1, keepingAwake: state.2)
            let tinted = NSImage(size: icon.size, flipped: false) { rect in
                icon.draw(in: rect)
                (dark ? NSColor.white : NSColor.black).set()
                rect.fill(using: .sourceAtop)
                return true
            }
            let origin = NSPoint(x: 40 + CGFloat(index) * (cell.width + 40), y: 40)
            tinted.draw(in: NSRect(origin: origin, size: cell))
        }
        canvas.unlockFocus()
        if let tiff = canvas.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let data = rep.representation(using: .png, properties: [:])
        {
            try? data.write(to: directory.appendingPathComponent("status-icons-\(suffix).png"))
        }
    }
}

