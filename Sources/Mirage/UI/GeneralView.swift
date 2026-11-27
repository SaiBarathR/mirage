import AppKit
import MirageCore
import SwiftUI

struct GeneralView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation
    @EnvironmentObject private var login: LaunchAtLogin
    @EnvironmentObject private var actions: AppActions
    @EnvironmentObject private var updates: UpdateChecker
    @State private var importedCount: Int?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(isOn: Binding(get: { login.isEnabled }, set: { login.setEnabled($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start Mirage at login")
                        Note("Brings your virtual displays back after a restart. Displays set to connect when Mirage starts come up right away.")
                    }
                }
                .accessibilityLabel("Start Mirage at login")
                if login.needsApproval {
                    HStack(spacing: 8) {
                        Label("macOS needs you to allow Mirage in Login Items.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.mirageAccentText)
                        Spacer()
                        Button("Open Login Items") { login.openLoginItemsSettings() }
                    }
                }
                if let failure = login.failure {
                    Label(failure, systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red)
                }
                if !login.isInApplicationsFolder {
                    Note("Mirage is running from \(Bundle.main.bundleURL.deletingLastPathComponent().path). Move it to Applications first so the login item still finds it later.")
                }
            }

            Section("Import") {
                let all = actions.betterDisplayConfigs()
                let found = manager.notYetImported(all)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Virtual screens from BetterDisplay")
                        if let importedCount {
                            Note("Imported \(importedCount) display\(importedCount == 1 ? "" : "s"). Each one has its own identity, so you can turn BetterDisplay's off when you're ready.")
                        } else if all.isEmpty {
                            Note("None found in BetterDisplay's settings.")
                        } else if found.isEmpty {
                            Note("Already imported: " + ListFormatter.localizedString(byJoining: all.map(\.name)) + ".")
                        } else {
                            Note("Found " + ListFormatter.localizedString(byJoining: found.map { "\($0.name) (\($0.summary))" }) + ".")
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Import") {
                        importedCount = found.count
                        if let last = manager.importConfigs(found) { navigation.selection = .display(last) }
                    }
                    .disabled(found.isEmpty)
                }
                .padding(.vertical, 2)
            }

            Section("Updates") {
                Toggle(isOn: $updates.checksAutomatically) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check for updates automatically")
                        Note("Once a day, Mirage asks GitHub for the latest release. Nothing is downloaded or installed.")
                    }
                }
                .accessibilityLabel("Check for updates automatically")
                HStack(spacing: 12) {
                    updateStatus
                    Spacer(minLength: 8)
                    if updates.availableRelease != nil {
                        Button("View Release") { updates.openRelease() }
                            .buttonStyle(AccentButtonStyle())
                    }
                    Button("Check Now") { Task { await updates.check(manual: true) } }
                        .disabled(updates.state == .checking)
                }
            }

            Section("About") {
                LabeledContent("Version", value: Self.version)
                LabeledContent("Virtual displays") {
                    if manager.isSupported {
                        Label("Available on macOS \(Self.macOSVersion)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.mirageConnected)
                    } else {
                        Label("Not available on this macOS", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                    }
                }
                LabeledContent("Settings file") {
                    HStack(spacing: 8) {
                        Text(manager.store.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button("Show in Finder") {
                            manager.saveNow()
                            NSWorkspace.shared.activateFileViewerSelecting([manager.store.fileURL])
                        }
                    }
                }
                Note("Virtual displays exist only while Mirage is running. Quitting Mirage disconnects them, and windows on them move to your other displays.")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var updateStatus: some View {
        switch updates.state {
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.secondary)
            }
        case .available(let release):
            Text("Mirage \(release.tagName.drop { $0 == "v" }) is available.")
                .foregroundStyle(Color.mirageAccentText)
        case .current:
            Text("Mirage \(updates.currentVersionText) is the latest version.").foregroundStyle(.secondary)
        case .failed:
            Text("Couldn't reach GitHub. Try again later.").foregroundStyle(.secondary)
        case .idle:
            Text("Not checked yet.").foregroundStyle(.secondary)
        }
    }

    static var macOSVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
            + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }
}
