import MirageCore
import SwiftUI

@MainActor
final class ManagerNavigation: ObservableObject {
    enum Item: Hashable {
        case display(UUID)
        case keepAwake
        case general
    }

    @Published var selection: Item?
}

/// Actions the views can't do themselves (they need AppKit windows).
@MainActor
final class AppActions: ObservableObject {
    var openPreview: (UUID) -> Void = { _ in }
    /// Virtual screens found in BetterDisplay's preferences.
    var betterDisplayConfigs: () -> [DisplayConfig] = { [] }
    /// Asks first when disconnecting would leave the Mac with no screen.
    var confirmDisconnect: (UUID) -> Bool = { _ in true }
    /// Asks before deleting a display (more firmly if it's the only screen).
    var confirmDelete: (UUID) -> Bool = { _ in true }
}

struct ManagerView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 340)
        } detail: {
            detail
                .frame(minWidth: 480)
        }
        .tint(.mirageAccent)
    }

    @ViewBuilder private var detail: some View {
        switch navigation.selection {
        case .display(let id) where manager.config(id) != nil:
            DisplayEditorView(id: id).id(id)
        case .keepAwake:
            KeepAwakeView()
        case .general:
            GeneralView()
        default:
            WelcomeView()
        }
    }
}

// MARK: Sidebar

struct SidebarView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation
    @EnvironmentObject private var actions: AppActions
    @EnvironmentObject private var keepAwake: KeepAwakeController
    @EnvironmentObject private var login: LaunchAtLogin

    var body: some View {
        List(selection: $navigation.selection) {
            Section("Virtual Displays") {
                ForEach(manager.displays) { config in
                    SidebarDisplayRow(config: config, phase: manager.phase(config.id),
                                      hasProblem: manager.problems[config.id] != nil)
                        .tag(ManagerNavigation.Item.display(config.id))
                        .contextMenu { rowMenu(config) }
                }
                .onMove { manager.move(fromOffsets: $0, toOffset: $1) }
                if manager.displays.isEmpty {
                    Text("No displays yet")
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
            }
            Section("Mirage") {
                HStack(spacing: 8) {
                    Label("Keep Awake", systemImage: "sun.max")
                    Spacer(minLength: 4)
                    if keepAwake.decision.level != nil {
                        StatusDot(color: .mirageConnected)
                            .accessibilityLabel("Active")
                    }
                }
                .tag(ManagerNavigation.Item.keepAwake)
                Label("General", systemImage: "gearshape")
                    .tag(ManagerNavigation.Item.general)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if !login.isEnabled, !manager.dismissedLoginHint, !manager.displays.isEmpty {
                    LoginHint()
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                }
                Divider()
                NewDisplayMenu(style: .sidebar)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .background(.bar)
        }
    }

    @ViewBuilder private func rowMenu(_ config: DisplayConfig) -> some View {
        Button(manager.isActive(config.id) ? "Disconnect" : "Connect") {
            if !manager.isActive(config.id) {
                manager.connect(config.id)
            } else if actions.confirmDisconnect(config.id) {
                manager.disconnect(config.id)
            }
        }
        Button("Duplicate") {
            if let id = manager.duplicate(config.id) { navigation.selection = .display(id) }
        }
        Divider()
        Button("Delete…", role: .destructive) {
            guard actions.confirmDelete(config.id) else { return }
            manager.remove(config.id)
            if navigation.selection == .display(config.id) { navigation.selection = nil }
        }
    }
}

struct SidebarDisplayRow: View {
    let config: DisplayConfig
    let phase: ConnectedDisplay.Phase?
    let hasProblem: Bool

    var body: some View {
        HStack(spacing: 10) {
            DisplayGlyph(resolution: config.resolution, isConnected: phase != nil, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(config.name.isEmpty ? "Untitled" : config.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(config.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if phase == .connecting {
                ProgressView().controlSize(.mini)
            } else if hasProblem {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.mirageAccentText)
                    .accessibilityLabel("Has a problem")
            } else if phase == .connected {
                StatusDot(color: .mirageConnected)
                    .accessibilityLabel("Connected")
            }
        }
        .padding(.vertical, 3)
    }
}

struct LoginHint: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var login: LaunchAtLogin

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "power")
                    .foregroundStyle(Color.mirageAccentText)
                    .padding(.top, 1)
                // No fixedSize here: SwiftUI measures a sidebar's minimum size
                // at a tiny width, and a fixed-height wrapped text then
                // demands hundreds of points and pushes the window taller.
                Text("Start Mirage at login so your displays come back after a restart.")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Button("Turn On") { login.setEnabled(true) }
                    .buttonStyle(AccentButtonStyle())
                Button("Not Now") { manager.dismissedLoginHint = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.mirageAccentWash))
    }
}

/// The "New Display" menu, used in the sidebar and on the welcome page.
struct NewDisplayMenu: View {
    enum Style { case sidebar, prominent }
    let style: Style
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation
    @EnvironmentObject private var actions: AppActions

    var body: some View {
        let menu = Menu {
            ForEach(PresetCategory.allCases, id: \.self) { category in
                Section(category.rawValue) {
                    ForEach(Presets.presets(in: category)) { preset in
                        Button(preset.menuTitle + (preset.hiDPI ? " · HiDPI" : "")) { add(preset) }
                    }
                }
            }
            Divider()
            Button("Custom…") {
                select(manager.add(DisplayConfig(name: "Virtual Display")))
            }
            let imports = manager.notYetImported(actions.betterDisplayConfigs())
            if !imports.isEmpty {
                Button("Import from BetterDisplay (\(imports.count))") { importBetterDisplay(imports) }
            }
        } label: {
            Label("New Display", systemImage: "plus")
        }
        switch style {
        case .sidebar:
            menu.menuStyle(.borderlessButton)
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
        case .prominent:
            menu.menuStyle(.button)
                .fixedSize()
        }
    }

    private func add(_ preset: ResolutionPreset) {
        select(manager.add(preset: preset))
    }

    private func importBetterDisplay(_ configs: [DisplayConfig]) {
        if let last = manager.importConfigs(configs) { select(last) }
    }

    private func select(_ id: UUID) {
        navigation.selection = .display(id)
    }
}

struct AccentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(controlSize == .small ? .callout.weight(.medium) : .body.weight(.medium))
            .foregroundStyle(Color(nsColor: NSColor(srgbRed: 0.16, green: 0.10, blue: 0.0, alpha: 1)))
            .padding(.horizontal, controlSize == .small ? 10 : 14)
            .padding(.vertical, controlSize == .small ? 3 : 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.mirageAccent.opacity(configuration.isPressed ? 0.75 : 1))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

// MARK: Welcome

struct WelcomeView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation
    @EnvironmentObject private var actions: AppActions

    private let quick: [ResolutionPreset] = [
        Presets.all.first { $0.resolution == Resolution(width: 1920, height: 1080) }!,
        Presets.all.first { $0.resolution == Resolution(width: 2560, height: 1440) }!,
        Presets.all.first { $0.resolution == Resolution(width: 3840, height: 2160) }!,
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                DisplayGlyph(resolution: Resolution(width: 16, height: 10), isConnected: false, size: 72)
                    .padding(.bottom, 4)
                Text(manager.displays.isEmpty ? "Create a virtual display" : "Choose a display")
                    .font(.title2.weight(.semibold))
                Text("A virtual display behaves like a real monitor: macOS can arrange, mirror, stream and record it, at any size and refresh rate you choose.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 420)
                    .fixedSize(horizontal: false, vertical: true)
                if !manager.isSupported {
                    Label("This version of macOS doesn't let apps create virtual displays.", systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                }
                HStack(spacing: 10) {
                    ForEach(quick) { preset in
                        Button {
                            navigation.selection = .display(manager.add(preset: preset))
                        } label: {
                            VStack(spacing: 6) {
                                DisplayGlyph(resolution: preset.resolution, isConnected: false, size: 30)
                                Text(preset.resolution.description).font(.callout.monospacedDigit())
                                Text(preset.hiDPI ? "HiDPI" : "1x").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 118, height: 84)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.secondary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.2)))
                    }
                }
                .padding(.top, 4)
                NewDisplayMenu(style: .prominent)
                let imports = manager.notYetImported(actions.betterDisplayConfigs())
                if !imports.isEmpty {
                    Button("Import \(imports.count) display\(imports.count == 1 ? "" : "s") from BetterDisplay") {
                        if let last = manager.importConfigs(imports) { navigation.selection = .display(last) }
                    }
                    .buttonStyle(.link)
                    .foregroundStyle(Color.mirageAccentText)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }
}
