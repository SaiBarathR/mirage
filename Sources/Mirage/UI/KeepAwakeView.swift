import MirageCore
import SwiftUI

struct KeepAwakeView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var keepAwake: KeepAwakeController

    private var settings: Binding<KeepAwakeSettings> {
        Binding(get: { manager.keepAwake }, set: { manager.keepAwake = $0 })
    }

    var body: some View {
        let value = manager.keepAwake
        Form {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.mirageAccent)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.mirageAccentWash))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep Awake").font(.title2.weight(.semibold))
                        Note("Stops the displays from sleeping while a virtual display is connected, so streams, recordings and remote sessions don't go dark.")
                    }
                }
                .padding(.vertical, 6)
                Toggle(isOn: settings.enabled) {
                    Text("Prevent display sleep while a virtual display is connected")
                }
            }

            Section("Status") {
                HStack(alignment: .top, spacing: 10) {
                    StatusDot(color: keepAwake.decision.level != nil ? .mirageConnected : .secondary.opacity(0.5))
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(keepAwake.decision.headline).font(.headline)
                        Note(keepAwake.decision.detail)
                    }
                }
                .padding(.vertical, 2)
                if let failure = keepAwake.failure {
                    Label(failure, systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                }
                if keepAwake.decision.level != nil {
                    Note("Listed in Terminal by pmset -g assertions as “\(keepAwake.decision.assertionName)”.")
                        .textSelection(.enabled)
                }
            }

            Section("What stays awake") {
                Picker("What stays awake", selection: settings.level) {
                    ForEach(KeepAwakeLevel.allCases, id: \.self) { level in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.title)
                            Text(level.detail).font(.callout).foregroundStyle(.secondary)
                        }
                        .tag(level)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(!value.enabled)
            }

            Section("Which displays count") {
                Picker("Which displays count", selection: settings.scope) {
                    ForEach(KeepAwakeScope.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(!value.enabled)
                if value.scope == .chosenDisplays {
                    if manager.displays.isEmpty {
                        Note("Create a virtual display first.")
                    }
                    ForEach(manager.displays) { config in
                        Toggle(isOn: Binding(
                            get: { manager.config(config.id)?.keepsAwake ?? false },
                            set: { on in
                                guard var updated = manager.config(config.id) else { return }
                                updated.keepsAwake = on
                                manager.update(updated)
                            }
                        )) {
                            HStack(spacing: 10) {
                                DisplayGlyph(resolution: config.resolution, isConnected: manager.isConnected(config.id), size: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(config.name)
                                    Text(manager.isConnected(config.id) ? "Connected" : "Not connected")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityLabel(config.name)
                        .disabled(!value.enabled)
                    }
                }
            }

            Section("Power") {
                if keepAwake.power.hasBattery {
                    Toggle(isOn: settings.pauseOnBattery) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pause on battery power")
                            Note("Lets the Mac sleep as usual while it isn't plugged in.")
                        }
                    }
                    .accessibilityLabel("Pause on battery power")
                    .disabled(!value.enabled)
                }
                Note("Keep Awake stops idle sleep only. Choosing Sleep from the Apple menu still sleeps the Mac. With the lid closed, macOS keeps a Mac awake only while it's plugged in and has a display connected, and a virtual display counts.")
            }
        }
        .formStyle(.grouped)
    }
}
