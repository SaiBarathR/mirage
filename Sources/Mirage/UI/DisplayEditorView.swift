import MirageCore
import SwiftUI

struct DisplayEditorView: View {
    let id: UUID
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var navigation: ManagerNavigation
    @EnvironmentObject private var actions: AppActions
    @State private var newWidth: Int?
    @State private var newHeight: Int?
    @State private var showsIdentity = false

    var body: some View {
        if manager.config(id) != nil {
            form(binding)
        }
    }

    private var binding: Binding<DisplayConfig> {
        Binding(
            get: { manager.config(id) ?? DisplayConfig(id: id) },
            set: { manager.update($0) }
        )
    }

    private func form(_ config: Binding<DisplayConfig>) -> some View {
        let value = config.wrappedValue
        let issues = value.issues
        return Form {
            Section { header(config) }
            if manager.isConnected(id) {
                pendingSection(value)
                liveSection(value)
            }
            resolutionSection(config, issues: issues)
            refreshSection(config, issues: issues)
            sizeSection(config, issues: issues)
            colorSection(config, issues: issues)
            arrangementSection(config, issues: issues)
            behaviourSection(config)
            identitySection(config)
            Section {
                HStack(spacing: 12) {
                    Button("Duplicate") {
                        if let copy = manager.duplicate(id) { navigation.selection = .display(copy) }
                    }
                    Spacer()
                    Button("Delete Display…", role: .destructive) {
                        if actions.confirmDelete(id) {
                            manager.remove(id)
                            navigation.selection = nil
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Header

    private func header(_ config: Binding<DisplayConfig>) -> some View {
        let value = config.wrappedValue
        let phase = manager.phase(id)
        return HStack(alignment: .center, spacing: 16) {
            DisplayGlyph(resolution: value.resolution, isConnected: phase != nil, size: 58)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Display name", text: config.name, prompt: Text("Display name"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                Text("\(value.summary) · \(value.resolution.aspectLabel)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                statusLine(phase)
            }
            Spacer(minLength: 12)
            Toggle("Connected", isOn: Binding(
                get: { manager.isActive(id) },
                set: { setConnection($0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.large)
            .disabled(!manager.isSupported)
            .help(manager.isActive(id) ? "Disconnect the display" : "Connect the display")
            // This large hidden-label switch exposes no press action to
            // VoiceOver on its own (found by testing), so give it one.
            .accessibilityAction { setConnection(!manager.isActive(id)) }
        }
        .padding(.vertical, 6)
    }

    private func setConnection(_ on: Bool) {
        if on {
            manager.connect(id)
        } else if actions.confirmDisconnect(id) {
            manager.disconnect(id)
        }
    }

    @ViewBuilder private func statusLine(_ phase: ConnectedDisplay.Phase?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch phase {
            case .connecting:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Connecting…")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            case .connected:
                HStack(spacing: 6) {
                    StatusDot(color: .mirageConnected)
                    Text("Connected as display \(manager.displayID(for: id).map(String.init) ?? "–")")
                }
                .font(.callout)
            case nil:
                HStack(spacing: 6) {
                    StatusDot(color: .secondary.opacity(0.5))
                    Text("Not connected")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if let problem = manager.problems[id] {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.mirageAccentText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Running display

    @ViewBuilder private func pendingSection(_ config: DisplayConfig) -> some View {
        let pending = manager.pendingApply(id)
        if pending != .none {
            Section {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.title3)
                        .foregroundStyle(Color.mirageAccentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Changes not applied yet").font(.headline)
                        Note(pending == .reconnect
                             ? "Applying reconnects the display, so its windows move to another display for a moment."
                             : "Applies to the running display without reconnecting it.")
                    }
                    Spacer(minLength: 8)
                    Button("Revert") { manager.revert(id) }
                    Button(pending == .reconnect ? "Reconnect" : "Apply") { manager.applyChanges(id) }
                        .buttonStyle(AccentButtonStyle())
                        .disabled(config.hasErrors || manager.phase(id) != .connected)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func liveSection(_ config: DisplayConfig) -> some View {
        let options = manager.modeOptions(id)
        let current = manager.currentMode(id)
        let isDefault = current.map {
            $0.resolution == config.resolution && $0.isHiDPI == config.hiDPI && abs($0.refreshRate - config.refreshRate) < 0.5
        } ?? true
        return Section {
            LabeledContent("Current mode") {
                HStack(spacing: 8) {
                    Picker("Current mode", selection: Binding(
                        get: { options.first { $0.isSameMode(as: current) }?.id ?? -1 },
                        set: { newID in
                            if let option = options.first(where: { $0.id == newID }) { manager.setMode(option, for: id) }
                        }
                    )) {
                        if !options.contains(where: { $0.isSameMode(as: current) }) {
                            Text(current?.title ?? "Unknown").tag(Int32(-1))
                        }
                        ForEach(options) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    Button("Make Default") { manager.makeCurrentModeDefault(id) }
                        .disabled(isDefault)
                }
            }
            Note("Mode changes here last until the display disconnects. Make Default starts the display in that mode every time.")
            LabeledContent("Preview") {
                Button("Open Preview Window") { actions.openPreview(id) }
            }
        } header: {
            Text("Running Display")
        }
    }

    // MARK: Resolution

    private func resolutionSection(_ config: Binding<DisplayConfig>, issues: [ConfigIssue]) -> some View {
        let value = config.wrappedValue
        let plan = ModePlan(config: value)
        return Section("Resolution") {
            LabeledContent("Preset") {
                Menu("Choose a Preset") {
                    ForEach(PresetCategory.allCases, id: \.self) { category in
                        Section(category.rawValue) {
                            ForEach(Presets.presets(in: category)) { preset in
                                Button(preset.menuTitle + (preset.hiDPI ? " · HiDPI" : "")) {
                                    var updated = config.wrappedValue
                                    updated.resolution = preset.resolution
                                    updated.hiDPI = preset.hiDPI
                                    updated.additionalResolutions = []
                                    updated.diagonalInches = PhysicalSize.typicalDiagonal(for: preset.resolution)
                                    config.wrappedValue = updated
                                }
                            }
                        }
                    }
                }
                .fixedSize()
            }
            LabeledContent("Size") {
                HStack(spacing: 6) {
                    NumberField(title: "Width", value: config.resolution.width)
                    Text("×").foregroundStyle(.secondary)
                    NumberField(title: "Height", value: config.resolution.height)
                    Text("points").foregroundStyle(.secondary)
                    Text(value.resolution.aspectLabel)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, alignment: .trailing)
                }
            }
            Picker("Orientation", selection: config.orientation) {
                ForEach(Orientation.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle(isOn: config.hiDPI) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("HiDPI (Retina)")
                    Note(value.hiDPI
                         ? "Draws \(value.pixelSize) pixels so text and images stay sharp, like a Retina screen."
                         : "Draws \(value.pixelSize) pixels, one per point. Turn on HiDPI for sharp text.")
                }
            }
            .accessibilityLabel("HiDPI (Retina)")
            Toggle(isOn: config.includeScaledModes) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Offer scaled sizes")
                    Note("Adds smaller and larger sizes of the same shape, so the display can be rescaled from System Settings like a built-in screen.")
                }
            }
            .accessibilityLabel("Offer scaled sizes")
            VStack(alignment: .leading, spacing: 8) {
                Text("Extra sizes")
                if value.additionalResolutions.isEmpty {
                    Note("Add sizes of any shape to switch between from the menu bar or System Settings.")
                }
                ForEach(Array(value.additionalResolutions.enumerated()), id: \.offset) { index, size in
                    HStack(spacing: 8) {
                        Text(size.description).monospacedDigit()
                        Text(size.aspectLabel).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            config.wrappedValue.additionalResolutions.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove \(size.description)")
                    }
                }
                HStack(spacing: 6) {
                    OptionalNumberField(title: "Width", value: $newWidth)
                    Text("×").foregroundStyle(.secondary)
                    OptionalNumberField(title: "Height", value: $newHeight)
                    Button("Add Size") {
                        guard let width = newWidth, let height = newHeight else { return }
                        let size = Resolution(width: width, height: height)
                        if size != value.resolution, !value.additionalResolutions.contains(size) {
                            config.wrappedValue.additionalResolutions.append(size)
                        }
                        newWidth = nil
                        newHeight = nil
                    }
                    .disabled((newWidth ?? 0) < ModePlan.minimumDimension || (newHeight ?? 0) < ModePlan.minimumDimension)
                    Spacer()
                }
            }
            .padding(.vertical, 2)
            ForEach(issues.filter { $0.field == .resolution }) { IssueText(issue: $0) }
            Note("Offers \(plan.sizes.count) size\(plan.sizes.count == 1 ? "" : "s") at \(value.allRefreshRates.count) refresh rate\(value.allRefreshRates.count == 1 ? "" : "s"), up to \(plan.maxPixels) pixels. macOS adds a few standard sizes of its own.")
        }
    }

    // MARK: Refresh rate

    private func refreshSection(_ config: Binding<DisplayConfig>, issues: [ConfigIssue]) -> some View {
        let value = config.wrappedValue
        var rates = Presets.refreshRates
        if !rates.contains(value.refreshRate) { rates.append(value.refreshRate) }
        rates.sort()
        return Section("Refresh Rate") {
            Picker("Default", selection: config.refreshRate) {
                ForEach(rates, id: \.self) { Text(Presets.refreshLabel($0)).tag($0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Also offer")
                FlowLayout(spacing: 6, rowSpacing: 6) {
                    ForEach(Presets.refreshRates, id: \.self) { rate in
                        ChipToggle(
                            title: Presets.refreshLabel(rate),
                            isOn: Binding(
                                get: { rate == value.refreshRate || value.additionalRefreshRates.contains(rate) },
                                set: { on in
                                    var rates = config.wrappedValue.additionalRefreshRates.filter { $0 != rate }
                                    if on { rates.append(rate) }
                                    config.wrappedValue.additionalRefreshRates = rates.sorted()
                                }
                            ),
                            isDisabled: rate == value.refreshRate
                        )
                        .help(rate == value.refreshRate ? "The default rate is always offered." : "")
                    }
                }
                Note("Streaming and remote-desktop apps can only send as many frames as the display draws. Higher rates use more GPU time.")
            }
            .padding(.vertical, 2)
            ForEach(issues.filter { $0.field == .refreshRate }) { IssueText(issue: $0) }
        }
    }

    // MARK: Physical size

    private func sizeSection(_ config: Binding<DisplayConfig>, issues: [ConfigIssue]) -> some View {
        let value = config.wrappedValue
        let mm = PhysicalSize.millimeters(diagonalInches: value.diagonalInches, resolution: value.resolution)
        let ppi = PhysicalSize.pixelsPerInch(pixels: value.pixelSize, diagonalInches: value.diagonalInches)
        let typical = PhysicalSize.typicalDiagonal(for: value.resolution)
        return Section("Physical Size") {
            LabeledContent("Diagonal") {
                HStack(spacing: 8) {
                    DecimalField(title: "Diagonal in inches", value: config.diagonalInches)
                    Text("inches").foregroundStyle(.secondary)
                    Stepper("Diagonal", value: config.diagonalInches, in: 1...300, step: 0.5)
                        .labelsHidden()
                    Button("Use Typical") { config.wrappedValue.diagonalInches = typical }
                        .disabled(abs(value.diagonalInches - typical) < 0.05)
                }
            }
            Note("\(Int(mm.width.rounded())) × \(Int(mm.height.rounded())) mm, \(Int(ppi.rounded())) pixels per inch. Apps that show things at actual size use this, and so does macOS when it picks a default scale.")
            ForEach(issues.filter { $0.field == .size }) { IssueText(issue: $0) }
        }
    }

    // MARK: Color

    private func colorSection(_ config: Binding<DisplayConfig>, issues: [ConfigIssue]) -> some View {
        let value = config.wrappedValue
        return Section("Color") {
            Picker("Color space", selection: config.colorGamut) {
                ForEach(ColorGamut.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Note(value.colorGamut.detail)
            if value.colorGamut == .custom {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("")
                        Text("x").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text("y").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    }
                    primaryRow("Red", config.customPrimaries.red)
                    primaryRow("Green", config.customPrimaries.green)
                    primaryRow("Blue", config.customPrimaries.blue)
                    primaryRow("White point", config.customPrimaries.white)
                }
                .padding(.vertical, 2)
                HStack {
                    Text("Start from").foregroundStyle(.secondary)
                    ForEach([ColorGamut.sRGB, .displayP3, .rec2020, .adobeRGB], id: \.self) { gamut in
                        Button(gamut.title) { config.wrappedValue.customPrimaries = gamut.primaries! }
                    }
                }
                .controlSize(.small)
            }
            ForEach(issues.filter { $0.field == .color }) { IssueText(issue: $0) }
        }
    }

    private func primaryRow(_ title: String, _ point: Binding<Chromaticity>) -> some View {
        GridRow {
            Text(title)
            DecimalField(title: "\(title) x", value: point.x, width: 80, fractionDigits: 4)
            DecimalField(title: "\(title) y", value: point.y, width: 80, fractionDigits: 4)
        }
    }

    // MARK: Arrangement

    private func arrangementSection(_ config: Binding<DisplayConfig>, issues: [ConfigIssue]) -> some View {
        let value = config.wrappedValue
        let candidates = manager.mirrorCandidates(excluding: id)
        let savedTarget = value.mirror.targetUUID
        let savedIsOnline = candidates.contains { $0.uuid == savedTarget }
        return Section("Arrangement") {
            Picker("Position", selection: config.placement) {
                ForEach(Placement.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(value.becomesMainDisplay)
            Picker("Mirroring", selection: config.mirror.kind) {
                ForEach(MirrorKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if value.mirror.kind != .off {
                Picker("Other display", selection: Binding(
                    get: { value.mirror.targetUUID },
                    set: { uuid in
                        config.wrappedValue.mirror.targetUUID = uuid
                        config.wrappedValue.mirror.targetName = uuid.flatMap { u in
                            candidates.first { $0.uuid == u }?.name ?? manager.knownName(forUUID: u)
                        }
                    }
                )) {
                    Text("Choose…").tag(String?.none)
                    ForEach(candidates) { display in
                        Text("\(display.name) (\(display.summary))").tag(Optional(display.uuid))
                    }
                    if let savedTarget, !savedIsOnline {
                        Text("\(value.mirror.targetName ?? "Saved display") (not connected)").tag(Optional(savedTarget))
                    }
                }
                Note(value.mirror.kind == .mirrorsTarget
                     ? "This display shows the same picture as the other one."
                     : "The other display shows this display's picture. Use this to give a monitor HiDPI or a resolution it doesn't offer.")
            }
            Toggle(isOn: config.becomesMainDisplay) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make this the main display")
                    Note("The menu bar and Dock move to it, and new windows open on it.")
                }
            }
            .accessibilityLabel("Make this the main display")
            ForEach(issues.filter { $0.field == .mirror }) { IssueText(issue: $0) }
        }
    }

    // MARK: Startup and power

    private func behaviourSection(_ config: Binding<DisplayConfig>) -> some View {
        Section("Startup and Power") {
            Toggle(isOn: config.connectAtLaunch) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect when Mirage starts")
                    Note("Virtual displays only exist while Mirage is running.")
                }
            }
            .accessibilityLabel("Connect when Mirage starts")
            Toggle(isOn: config.keepsAwake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Counts for Keep Awake")
                    Note(manager.keepAwake.scope == .anyDisplay
                         ? "Keep Awake currently counts every virtual display. Limit it to chosen displays in Keep Awake to use this."
                         : "While this display is connected, Keep Awake stops the displays from sleeping.")
                }
            }
            .accessibilityLabel("Counts for Keep Awake")
        }
    }

    // MARK: Identity

    private func identitySection(_ config: Binding<DisplayConfig>) -> some View {
        let value = config.wrappedValue
        return Section {
            DisclosureGroup("Identity", isExpanded: $showsIdentity) {
                LabeledContent("Vendor") {
                    HStack(spacing: 8) {
                        if let letters = DisplayIdentity.pnpLetters(value.vendorID) {
                            Text(letters).foregroundStyle(.secondary).font(.body.monospaced())
                        }
                        HexField(title: "Vendor", value: config.vendorID, digits: 4)
                    }
                }
                LabeledContent("Product") {
                    HexField(title: "Product", value: config.productID, digits: 4)
                }
                LabeledContent("Serial number") {
                    HexField(title: "Serial number", value: config.serialNumber)
                }
                HStack(alignment: .top, spacing: 12) {
                    Note("macOS remembers each identity's arrangement, mode and color profile. A new identity makes macOS treat this as a display it has never seen.")
                    Spacer(minLength: 8)
                    Button("New Identity") { config.wrappedValue.identity = .random() }
                }
                .padding(.top, 2)
            }
        }
    }
}
