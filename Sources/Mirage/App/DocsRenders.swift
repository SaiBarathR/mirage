import AppKit
import MirageCore
import SwiftUI

/// `Mirage --render-docs <dir>`: clean, realistic screens for the website,
/// README and videos. Same offscreen drawing as `--render-ui`, but with
/// tidy data and no test-only states or paths. Like every offscreen render
/// (and the sibling apps' screenshots), controls draw in the inactive style.
@MainActor
enum DocsRenders {
    static func run(directory: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        LaunchAtLogin.rendersAsInstalled = true
        // The path shown in General is the real default; snapshots never save.
        let realStore = ConfigStore.defaultStore(environment: [:])

        // One imported display, as after a first run.
        let imported = DisplayConfig(name: "Virtual 16:9", resolution: Resolution(width: 1920, height: 1080), hiDPI: true)
        let importedEnv = Snapshots.makeEnvironment(MirageConfiguration(displays: [imported], hasLaunchedBefore: true),
                                                    store: realStore)
        let connectedEnv = Snapshots.makeEnvironment(MirageConfiguration(displays: [imported], hasLaunchedBefore: true,
                                                                         dismissedLoginHint: true), store: realStore)
        connectedEnv.manager.previewConnect(imported.id)
        connectedEnv.keepAwake.reevaluate()

        // A fuller setup for the hero shots.
        let studio = DisplayConfig(name: "Studio", resolution: Resolution(width: 1920, height: 1080), hiDPI: true,
                                   refreshRate: 60, additionalRefreshRates: [120])
        let stream = DisplayConfig(name: "Stream 4K", resolution: Resolution(width: 3840, height: 2160), hiDPI: false,
                                   connectAtLaunch: false)
        let portrait = DisplayConfig(name: "Portrait", resolution: Resolution(width: 1080, height: 1920), hiDPI: true)
        let full = Snapshots.makeEnvironment(MirageConfiguration(displays: [studio, stream, portrait], hasLaunchedBefore: true,
                                                                 dismissedLoginHint: true), store: realStore)
        full.manager.previewConnect(studio.id)
        full.manager.previewConnect(portrait.id)
        full.manager.previewSystemDisplays([
            SystemDisplay(id: 1, uuid: "BUILTIN", name: "Built-in Retina Display", isBuiltIn: true, isMain: true,
                          isMirage: false, bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117),
                          pixelSize: Resolution(width: 3456, height: 2234), mirrorsDisplay: 0),
        ])
        full.keepAwake.reevaluate()

        // Studio with an edit waiting to be applied (default 60 → 120 Hz).
        var pendingStudio = studio
        pendingStudio.refreshRate = 120
        pendingStudio.additionalRefreshRates = [60]
        let pending = Snapshots.makeEnvironment(MirageConfiguration(displays: [pendingStudio, stream, portrait],
                                                                    hasLaunchedBefore: true, dismissedLoginHint: true),
                                                store: realStore)
        pending.manager.previewConnect(pendingStudio.id, applied: studio)
        pending.manager.previewConnect(portrait.id)
        pending.keepAwake.reevaluate()

        // The same edit once applied.
        let applied = Snapshots.makeEnvironment(MirageConfiguration(displays: [pendingStudio, stream, portrait],
                                                                    hasLaunchedBefore: true, dismissedLoginHint: true),
                                                store: realStore)
        applied.manager.previewConnect(pendingStudio.id)
        applied.manager.previewConnect(portrait.id)
        applied.keepAwake.reevaluate()

        let empty = Snapshots.makeEnvironment(MirageConfiguration(hasLaunchedBefore: true), store: realStore)

        let size = ManagerWindowController.contentSize
        let scenes: [(String, AppEnvironment, ManagerNavigation.Item?, NSSize, () -> Void)] = [
            ("welcome", empty, nil, size, {}),
            ("imported", importedEnv, .display(imported.id), size, {}),
            ("connected", connectedEnv, .display(imported.id), size, {}),
            ("studio", full, .display(studio.id), size, {}),
            ("studio-tall", full, .display(studio.id), NSSize(width: 940, height: 2560), {}),
            ("stream", full, .display(stream.id), size, {}),
            ("pending", pending, .display(pendingStudio.id), size, {}),
            ("applied", applied, .display(pendingStudio.id), size, {}),
            ("keep-awake", full, .keepAwake, size, {
                var settings = full.manager.keepAwake
                settings.scope = .anyDisplay
                full.manager.keepAwake = settings
                full.keepAwake.reevaluate()
            }),
            ("keep-awake-chosen", full, .keepAwake, NSSize(width: 940, height: 900), {
                var settings = full.manager.keepAwake
                settings.scope = .chosenDisplays
                full.manager.keepAwake = settings
                full.keepAwake.reevaluate()
            }),
            ("general", full, .general, NSSize(width: 940, height: 760), {}),
        ]

        for (suffix, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let appearance = NSAppearance(named: name)
            app.appearance = appearance
            for (scene, environment, selection, windowSize, setup) in scenes {
                setup()
                environment.navigation.selection = selection
                let window = Snapshots.SnapshotWindow(
                    contentRect: NSRect(origin: .zero, size: windowSize),
                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                    backing: .buffered, defer: false)
                window.title = "Mirage"
                window.toolbarStyle = .unified
                window.appearance = appearance
                let hosting = NSHostingController(rootView: environment.wrap(ManagerView()))
                hosting.sizingOptions = []
                hosting.view.frame = NSRect(origin: .zero, size: windowSize)
                window.contentViewController = hosting
                Snapshots.capture(window, to: directory.appendingPathComponent("\(scene)-\(suffix).png"))
                window.close()
            }
        }
        app.appearance = nil
        print("Rendered to \(directory.path)")
        exit(0)
    }
}
