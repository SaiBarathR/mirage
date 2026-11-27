import AppKit
import SwiftUI

/// The main window. While it's open Mirage shows in the Dock and the app
/// switcher; when it closes Mirage goes back to living in the menu bar.
@MainActor
final class ManagerWindowController: NSWindowController, NSWindowDelegate {
    static let contentSize = NSSize(width: 940, height: 680)
    static let minimumSize = NSSize(width: 760, height: 520)

    let navigation: ManagerNavigation

    init(environment: AppEnvironment) {
        navigation = environment.navigation
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "Mirage"
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.minimumSize
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .automatic
        let hosting = NSHostingController(rootView: environment.wrap(ManagerView()))
        // The window decides its own size; SwiftUI would otherwise grow it to
        // the full height of the longest form.
        hosting.sizingOptions = []
        // Size the view before attaching it, so the window never lays out at
        // an intermediate size (scroll views would keep that offset and start
        // scrolled under the title bar).
        hosting.view.frame = NSRect(origin: .zero, size: Self.contentSize)
        window.contentViewController = hosting
        window.setFrameAutosaveName("MirageManager")
        super.init(window: window)
        window.delegate = self
        if !window.setFrameUsingName("MirageManager") { window.center() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(selecting item: ManagerNavigation.Item? = nil) {
        if let item { navigation.selection = item }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Stay in the Dock while a preview window is still open.
        let others = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.styleMask.contains(.titled) }
        if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Everything the SwiftUI views read, injected in one place.
@MainActor
struct AppEnvironment {
    let manager: DisplayManager
    let keepAwake: KeepAwakeController
    let login: LaunchAtLogin
    let navigation: ManagerNavigation
    let actions: AppActions
    let updates: UpdateChecker

    func wrap<V: View>(_ view: V) -> some View {
        view
            .environmentObject(updates)
            .environmentObject(manager)
            .environmentObject(keepAwake)
            .environmentObject(login)
            .environmentObject(navigation)
            .environmentObject(actions)
    }
}
