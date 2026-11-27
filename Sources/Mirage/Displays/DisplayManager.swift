import AppKit
import Combine
import CVirtualDisplay
import MirageCore

/// A virtual display Mirage has created and is holding open.
struct ConnectedDisplay {
    enum Phase: Equatable {
        /// Created (or about to be); waiting for WindowServer to list it so
        /// its mode and arrangement can be set.
        case connecting
        case connected
    }

    /// nil only in snapshot renders.
    let handle: VirtualDisplay?
    /// Identifies this connection, as opposed to a later one of the same display.
    let token: UUID
    let displayID: CGDirectDisplayID
    /// The real maximum pixel size the display was created with.
    let framebuffer: Resolution
    /// The config the running display was built from.
    var applied: DisplayConfig
    var phase: Phase
    var connectedAt: Date?
    /// The display that was main before this one took over, to hand it back.
    var previousMainUUID: String?
}

/// Owns the saved configs and the live virtual displays.
@MainActor
final class DisplayManager: ObservableObject {
    @Published private(set) var configuration: MirageConfiguration
    @Published private(set) var connected: [UUID: ConnectedDisplay] = [:]
    @Published private(set) var systemDisplays: [SystemDisplay] = []
    /// The last problem per display, shown under its header until it next connects.
    @Published private(set) var problems: [UUID: String] = [:]
    /// Displays waiting to connect (cooldown or retry).
    @Published private(set) var scheduled: Set<UUID> = []

    let store: ConfigStore
    let isSupported: Bool
    /// Snapshot renders fake their connected state and never save.
    let isPreview: Bool

    /// Names of displays seen earlier, by UUID, for mirror targets that are
    /// currently hidden inside a mirror set.
    private var knownNames: [String: String] = [:]
    private var saveScheduled = false
    private var pendingTasks: [UUID: Task<Void, Never>] = [:]
    private var lastDisconnect: [UUID: Date] = [:]
    private var retryCounts: [UUID: Int] = [:]
    private var modeRefusals: [UUID: Int] = [:]
    /// The settings a display ran with before an Apply that reconnects it, to
    /// fall back to if macOS refuses the new ones.
    private var rollbacks: [UUID: DisplayConfig] = [:]
    private var refreshScheduled = false

    init(store: ConfigStore, configuration: MirageConfiguration, isPreview: Bool = false) {
        self.store = store
        self.configuration = configuration
        self.isPreview = isPreview
        self.isSupported = VirtualDisplay.isAvailable
        guard !isPreview else { return }
        CGDisplayRegisterReconfigurationCallback(displayReconfigured, Unmanaged.passUnretained(self).toOpaque())
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        }
        refreshSystemDisplays()
    }

    // MARK: Configs

    var displays: [DisplayConfig] { configuration.displays }

    func config(_ id: UUID) -> DisplayConfig? {
        configuration.displays.first { $0.id == id }
    }

    func update(_ config: DisplayConfig) {
        let config = config.sanitized
        guard let index = configuration.displays.firstIndex(where: { $0.id == config.id }) else { return }
        guard configuration.displays[index] != config else { return }
        configuration.displays[index] = config
        // Changes the running display doesn't care about are live at once.
        if var entry = connected[config.id],
           config.applyKind(comparedTo: entry.applied, framebuffer: entry.framebuffer) == .none
        {
            entry.applied = config
            connected[config.id] = entry
        }
        scheduleSave()
    }

    @discardableResult
    func add(_ config: DisplayConfig) -> UUID {
        var config = config.sanitized
        config.name = uniqueName(config.name)
        configuration.displays.append(config)
        scheduleSave()
        return config.id
    }

    @discardableResult
    func add(preset: ResolutionPreset) -> UUID {
        add(DisplayConfig(name: preset.name.isEmpty ? "Virtual \(preset.resolution.aspectLabel)" : "Virtual \(preset.name)",
                          resolution: preset.resolution, hiDPI: preset.hiDPI))
    }

    func duplicate(_ id: UUID) -> UUID? {
        guard let config = config(id) else { return nil }
        return add(config.duplicated())
    }

    func remove(_ id: UUID) {
        disconnect(id)
        configuration.displays.removeAll { $0.id == id }
        problems[id] = nil
        scheduleSave()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        configuration.displays.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    var keepAwake: KeepAwakeSettings {
        get { configuration.keepAwake }
        set {
            guard newValue != configuration.keepAwake else { return }
            configuration.keepAwake = newValue
            scheduleSave()
        }
    }

    func markLaunched() {
        guard !configuration.hasLaunchedBefore else { return }
        configuration.hasLaunchedBefore = true
        scheduleSave()
    }

    var dismissedLoginHint: Bool {
        get { configuration.dismissedLoginHint }
        set {
            configuration.dismissedLoginHint = newValue
            scheduleSave()
        }
    }

    private func uniqueName(_ name: String) -> String {
        let names = Set(configuration.displays.map(\.name))
        guard names.contains(name) else { return name }
        var index = 2
        while names.contains("\(name) \(index)") { index += 1 }
        return "\(name) \(index)"
    }

    private func scheduleSave() {
        guard !isPreview, !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    func saveNow() {
        saveScheduled = false
        guard !isPreview else { return }
        do {
            try store.save(configuration)
        } catch {
            NSLog("Mirage: couldn't save the configuration: \(error)")
        }
    }

    // MARK: Connection

    /// Connected, or about to be (waiting out the cooldown or a retry).
    func isActive(_ id: UUID) -> Bool { connected[id] != nil || scheduled.contains(id) }
    func isConnected(_ id: UUID) -> Bool { connected[id] != nil }
    func phase(_ id: UUID) -> ConnectedDisplay.Phase? {
        connected[id]?.phase ?? (scheduled.contains(id) ? .connecting : nil)
    }
    func displayID(for id: UUID) -> CGDirectDisplayID? { connected[id]?.displayID }
    var connectedCount: Int { connected.count }

    /// WindowServer needs a moment to let go of a display before one with the
    /// same identity is created again.
    static let cooldown: TimeInterval = 0.6
    /// A connection that lasts this long resets the retry backoff.
    static let stableAfter: TimeInterval = 60

    func setConnected(_ id: UUID, _ on: Bool) {
        on ? connect(id) : disconnect(id)
    }

    func connectAtLaunch() {
        for config in configuration.displays where config.connectAtLaunch {
            connect(config.id)
        }
    }

    /// Connects because the user (or launch) asked to.
    func connect(_ id: UUID) {
        cancelPending(id)
        retryCounts[id] = 0
        modeRefusals[id] = 0
        rollbacks[id] = nil
        guard connected[id] == nil, config(id) != nil else { return }
        if let last = lastDisconnect[id], Date().timeIntervalSince(last) < Self.cooldown {
            schedule(id, after: Self.cooldown - Date().timeIntervalSince(last))
        } else {
            attempt(id)
        }
    }

    /// Disconnects because the user asked to; also stops any pending retry.
    func disconnect(_ id: UUID) {
        cancelPending(id)
        retryCounts[id] = 0
        rollbacks[id] = nil
        problems[id] = nil
        teardown(id)
    }

    func disconnectAll() {
        for id in Array(connected.keys) + Array(scheduled) { disconnect(id) }
    }

    private func schedule(_ id: UUID, after delay: TimeInterval) {
        pendingTasks[id]?.cancel()
        scheduled.insert(id)
        pendingTasks[id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.pendingTasks[id] = nil
            self.scheduled.remove(id)
            self.attempt(id)
        }
    }

    private func cancelPending(_ id: UUID) {
        pendingTasks.removeValue(forKey: id)?.cancel()
        scheduled.remove(id)
    }

    private enum AttemptResult {
        case started
        /// The config itself is wrong; retrying won't help.
        case invalid(String)
        /// The system refused; worth trying again.
        case refused(String)
    }

    private func attempt(_ id: UUID) {
        guard connected[id] == nil else { return }
        let result = startConnection(id)
        if case .started = result {
            rollbacks[id] = nil
            return
        }
        let message: String
        switch result {
        case .invalid(let text), .refused(let text): message = text
        case .started: return
        }
        // An Apply that reconnects took the working display down first; if
        // the new settings fail, bring the old ones back rather than leave
        // nothing on screen.
        if let previous = rollbacks.removeValue(forKey: id), case .started = startConnection(id, using: previous) {
            problems[id] = "\(message) The previous settings are back on; the new ones aren't applied."
            return
        }
        if case .refused = result {
            retryLater(id, because: message)
        } else {
            problems[id] = message
        }
    }

    private func retryLater(_ id: UUID, because message: String) {
        let count = retryCounts[id, default: 0]
        // Each attempt adds and removes a display, which reshuffles every
        // screen, so ordinary displays give up after a few minutes. Displays
        // that connect at launch never do: they may be a remote Mac's only screen.
        let keepsTrying = config(id)?.connectAtLaunch ?? false
        guard let delay = RetryPolicy.delay(attempt: count, keepsTrying: keepsTrying) else {
            problems[id] = "\(message) Gave up after \(count) tries; turn the display on to try again."
            return
        }
        retryCounts[id] = count + 1
        problems[id] = count >= RetryPolicy.fastDelays.count
            ? "\(message) Still trying every minute…" : "\(message) Trying again in \(Int(delay)) s…"
        schedule(id, after: max(delay, Self.cooldown))
    }

    private func startConnection(_ id: UUID, using override: DisplayConfig? = nil) -> AttemptResult {
        guard let config = override ?? config(id) else { return .invalid("The display no longer exists.") }
        guard isSupported else { return .invalid("This version of macOS doesn't let apps create virtual displays.") }
        if let issue = config.issues.first(where: { $0.severity == .error }) { return .invalid(issue.message) }

        let plan = ModePlan(config: config)
        let descriptor = VirtualDisplayDescriptor()
        descriptor.name = config.name
        descriptor.vendorID = config.vendorID
        descriptor.productID = config.productID
        descriptor.serialNumber = config.serialNumber
        descriptor.maxPixelsWide = UInt32(plan.maxPixels.width)
        descriptor.maxPixelsHigh = UInt32(plan.maxPixels.height)
        descriptor.sizeInMillimeters = PhysicalSize.millimeters(diagonalInches: config.diagonalInches,
                                                                resolution: config.resolution)
        let primaries = config.effectivePrimaries
        descriptor.redPrimary = CGPoint(x: primaries.red.x, y: primaries.red.y)
        descriptor.greenPrimary = CGPoint(x: primaries.green.x, y: primaries.green.y)
        descriptor.bluePrimary = CGPoint(x: primaries.blue.x, y: primaries.blue.y)
        descriptor.whitePoint = CGPoint(x: primaries.white.x, y: primaries.white.y)

        // Each connection has its own token, so a late callback from an old
        // display can never act on a newer one (display IDs can be reused).
        let token = UUID()
        guard let handle = VirtualDisplay(descriptor: descriptor, onTerminate: { [weak self] in
            MainActor.assumeIsolated { self?.handleLost(id, token: token, reason: "macOS removed the display.") }
        }) else {
            return .refused("macOS refused to create the display.")
        }
        guard handle.apply(plan.modes.map(Self.virtualMode), hiDPI: plan.hiDPI) else {
            handle.invalidate()
            // Retry a refusal a few times (it can be a hiccup at login), then
            // stop: the same modes would only be refused again, adding and
            // removing a display each time.
            let refusals = modeRefusals[id, default: 0] + 1
            modeRefusals[id] = refusals
            let message = "macOS refused the display's modes."
            return refusals <= RetryPolicy.modeRefusalRetries
                ? .refused(message) : .invalid(message + " Try fewer sizes or refresh rates.")
        }
        modeRefusals[id] = 0
        problems[id] = nil
        connected[id] = ConnectedDisplay(handle: handle, token: token, displayID: handle.displayID,
                                         framebuffer: plan.maxPixels, applied: config, phase: .connecting)
        Task { await finishConnecting(id, token: token, config: config, previous: nil) }
        return .started
    }

    /// Removes the display now (no retry).
    private func teardown(_ id: UUID) {
        guard let entry = connected.removeValue(forKey: id) else { return }
        // Give a display that was showing this one its own picture back first.
        if entry.applied.mirror.kind == .targetMirrorsThis {
            reconfigure { self.undoMirror(entry.applied.mirror, displayID: entry.displayID, in: $0) }
        }
        entry.handle?.invalidate()
        lastDisconnect[id] = Date()
        scheduleRefresh()
    }

    /// The system took the display away (WindowServer restart, the display
    /// went offline). Keep trying to bring it back: on a headless Mac it may
    /// be the only screen.
    private func handleLost(_ id: UUID, token: UUID, reason: String) {
        guard let entry = connected[id], entry.token == token else { return }
        connected[id] = nil
        entry.handle?.invalidate()
        lastDisconnect[id] = Date()
        if let since = entry.connectedAt, Date().timeIntervalSince(since) > Self.stableAfter {
            retryCounts[id] = 0
        }
        scheduleRefresh()
        retryLater(id, because: reason)
    }

    /// Whether turning this display off would leave the Mac showing nothing:
    /// no other awake display, apart from ones mirroring this one (they get
    /// their own picture back).
    func isOnlyScreen(_ id: UUID) -> Bool {
        guard !isPreview, let own = displayID(for: id) else { return false }
        return !SystemDisplays.onlineIDs().contains { other in
            let mirrors = CGDisplayMirrorsDisplay(other)
            return other != own && CGDisplayIsAsleep(other) == 0
                && (mirrors == kCGNullDirectDisplay || mirrors == own)
        }
    }

    /// The configs not already added by an earlier import (same name and size).
    func notYetImported(_ configs: [DisplayConfig]) -> [DisplayConfig] {
        configs.filter { candidate in
            !configuration.displays.contains { $0.name == candidate.name && $0.resolution == candidate.resolution }
        }
    }

    /// Adds the configs that aren't there yet; returns the last added.
    @discardableResult
    func importConfigs(_ configs: [DisplayConfig]) -> UUID? {
        var last: UUID?
        for config in notYetImported(configs) { last = add(config) }
        return last
    }

    /// What applying the edited config to the running display involves.
    func pendingApply(_ id: UUID) -> ApplyKind {
        guard let entry = connected[id], let config = config(id) else { return .none }
        return config.applyKind(comparedTo: entry.applied, framebuffer: entry.framebuffer)
    }

    /// Throws away edits that haven't been applied to the running display.
    func revert(_ id: UUID) {
        guard let entry = connected[id] else { return }
        var restored = entry.applied
        // Keep the edits that never need applying.
        if let current = config(id) {
            restored.connectAtLaunch = current.connectAtLaunch
            restored.keepsAwake = current.keepsAwake
        }
        update(restored)
    }

    func applyChanges(_ id: UUID) {
        guard let entry = connected[id], let config = config(id), entry.phase == .connected else { return }
        if let issue = config.issues.first(where: { $0.severity == .error }) {
            problems[id] = issue.message
            return
        }
        problems[id] = nil
        switch config.applyKind(comparedTo: entry.applied, framebuffer: entry.framebuffer) {
        case .none:
            connected[id]?.applied = config
        case .arrangement:
            if arrange(id, displayID: entry.displayID, config: config, previous: entry.applied, mode: nil) {
                connected[id]?.applied = config
            }
        case .modes:
            let plan = ModePlan(config: config)
            guard entry.handle?.apply(plan.modes.map(Self.virtualMode), hiDPI: plan.hiDPI) == true else {
                problems[id] = "macOS refused the new modes."
                return
            }
            connected[id]?.applied = config
            connected[id]?.phase = .connecting
            Task { await finishConnecting(id, token: entry.token, config: config, previous: entry.applied) }
        case .reconnect:
            rollbacks[id] = entry.applied
            teardown(id)
            schedule(id, after: Self.cooldown)
        }
    }

    private func finishConnecting(_ id: UUID, token: UUID, config: DisplayConfig, previous: DisplayConfig?) async {
        let plan = ModePlan(config: config)
        var mode: CGDisplayMode?
        var displayID: CGDirectDisplayID = 0
        // WindowServer lists the display and its modes a few hundred
        // milliseconds after creation.
        for _ in 0..<50 {
            guard let entry = connected[id], entry.token == token else { return }
            displayID = entry.displayID
            if SystemDisplays.isOnline(displayID),
               let match = SystemDisplays.cgMode(for: displayID, matching: plan.preferred, scale: plan.scale)
            {
                mode = match
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard connected[id]?.token == token else { return }
        arrange(id, displayID: displayID, config: config, previous: previous, mode: mode)
        if mode == nil {
            problems[id] = "Connected, but macOS didn't offer \(plan.preferred.resolution) at \(Presets.refreshLabel(plan.preferred.refreshRate))."
        }
        connected[id]?.phase = .connected
        if connected[id]?.connectedAt == nil { connected[id]?.connectedAt = Date() }
        scheduleRefresh()
    }

    // MARK: Arrangement

    /// Sets the mode, position, mirroring and main-display choice. Returns
    /// false (and records a problem) if macOS refused part of it.
    @discardableResult
    private func arrange(_ id: UUID, displayID: CGDirectDisplayID, config: DisplayConfig,
                         previous: DisplayConfig?, mode: CGDisplayMode?) -> Bool
    {
        let mirrorChanged = previous.map { $0.mirror.kind != config.mirror.kind || $0.mirror.targetUUID != config.mirror.targetUUID } ?? true
        // Undo the old mirror in its own transaction, so the rest works from
        // the real arrangement rather than the one about to stop existing.
        if mirrorChanged, let previous, previous.mirror.kind != .off {
            reconfigure { self.undoMirror(previous.mirror, displayID: displayID, in: $0) }
        }
        // Left and above need the display's real size: the preferred mode may
        // not exist, or another mode may have been picked since.
        let size = mode.map { CGSize(width: $0.width, height: $0.height) } ?? CGDisplayBounds(displayID).size
        let wantsMirror = mirrorChanged && config.mirror.kind != .off
        let previousMain = CGMainDisplayID()

        let succeeded = reconfigure { transaction in
            if let mode { CGConfigureDisplayWithDisplayMode(transaction, displayID, mode, nil) }
            self.position(id, displayID: displayID, config: config, previous: previous, size: size,
                          main: previousMain, in: transaction)
            if wantsMirror { self.mirror(config.mirror, displayID: displayID, in: transaction) }
        }
        if succeeded {
            if config.becomesMainDisplay {
                if previousMain != displayID {
                    connected[id]?.previousMainUUID = SystemDisplays.uuid(for: previousMain)
                }
            } else {
                // Main was handed back (or never taken).
                connected[id]?.previousMainUUID = nil
            }
            return true
        }
        // Keep at least the mode and a plain position.
        reconfigure { transaction in
            if let mode { CGConfigureDisplayWithDisplayMode(transaction, displayID, mode, nil) }
            if previousMain != displayID,
               let origin = config.placement.origin(size: size, main: CGDisplayBounds(previousMain))
            {
                CGConfigureDisplayOrigin(transaction, displayID, Int32(origin.x), Int32(origin.y))
            }
        }
        problems[id] = "macOS didn't accept the arrangement (mirroring or main display). The mode was still set."
        return false
    }

    private func position(_ id: UUID, displayID: CGDirectDisplayID, config: DisplayConfig, previous: DisplayConfig?,
                          size: CGSize, main: CGDirectDisplayID, in transaction: CGDisplayConfigRef)
    {
        if config.becomesMainDisplay {
            if main != displayID { shiftAll(makingMain: displayID, in: transaction) }
            return
        }
        if main == displayID {
            // Only hand main back if Mirage took it; if macOS chose this
            // display (it's the only one, say), leave it.
            guard previous?.becomesMainDisplay == true,
                  let target = connected[id]?.previousMainUUID.flatMap(SystemDisplays.displayID(forUUID:))
                    ?? fallbackMain(excluding: displayID)
            else { return }
            shiftAll(makingMain: target, in: transaction)
            let targetSize = CGDisplayBounds(target).size
            if let origin = config.placement.origin(size: size, main: CGRect(origin: .zero, size: targetSize)) {
                CGConfigureDisplayOrigin(transaction, displayID, Int32(origin.x), Int32(origin.y))
            }
            return
        }
        if let origin = config.placement.origin(size: size, main: CGDisplayBounds(main)) {
            CGConfigureDisplayOrigin(transaction, displayID, Int32(origin.x), Int32(origin.y))
        }
    }

    /// The main display is the one at the origin; move every display by the
    /// same amount so `target` lands there and the arrangement keeps its shape.
    private func shiftAll(makingMain target: CGDirectDisplayID, in transaction: CGDisplayConfigRef) {
        let offset = CGDisplayBounds(target).origin
        for other in SystemDisplays.onlineIDs() where CGDisplayMirrorsDisplay(other) == kCGNullDirectDisplay {
            let origin = CGDisplayBounds(other).origin
            CGConfigureDisplayOrigin(transaction, other, Int32(origin.x - offset.x), Int32(origin.y - offset.y))
        }
    }

    /// Where main goes when the display that had it is gone: the built-in
    /// screen, else any other real display, else any other display.
    private func fallbackMain(excluding displayID: CGDirectDisplayID) -> CGDirectDisplayID? {
        let candidates = SystemDisplays.onlineIDs().filter {
            $0 != displayID && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay
        }
        return candidates.first { CGDisplayIsBuiltin($0) != 0 }
            ?? candidates.first { CGDisplayVendorNumber($0) != DisplayIdentity.mirageVendorID }
            ?? candidates.first
    }

    private func mirror(_ mirror: MirrorSetting, displayID: CGDirectDisplayID, in transaction: CGDisplayConfigRef) {
        guard let uuid = mirror.targetUUID, let target = SystemDisplays.displayID(forUUID: uuid),
              target != displayID else { return }
        switch mirror.kind {
        case .mirrorsTarget: CGConfigureDisplayMirrorOfDisplay(transaction, displayID, target)
        case .targetMirrorsThis: CGConfigureDisplayMirrorOfDisplay(transaction, target, displayID)
        case .off: break
        }
    }

    private func undoMirror(_ mirror: MirrorSetting, displayID: CGDirectDisplayID, in transaction: CGDisplayConfigRef) {
        switch mirror.kind {
        case .off:
            break
        case .mirrorsTarget:
            if CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay {
                CGConfigureDisplayMirrorOfDisplay(transaction, displayID, kCGNullDirectDisplay)
            }
        case .targetMirrorsThis:
            if let uuid = mirror.targetUUID, let target = SystemDisplays.displayID(forUUID: uuid),
               CGDisplayMirrorsDisplay(target) == displayID
            {
                CGConfigureDisplayMirrorOfDisplay(transaction, target, kCGNullDirectDisplay)
            }
        }
    }

    /// Runs `body` inside a display configuration transaction for this login
    /// session. Mirage re-applies its own settings every time it connects, so
    /// nothing needs to outlive the session.
    @discardableResult
    private func reconfigure(_ body: (CGDisplayConfigRef) -> Void) -> Bool {
        var transaction: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&transaction) == .success, let transaction else { return false }
        body(transaction)
        return CGCompleteDisplayConfiguration(transaction, .forSession) == .success
    }

    private static func virtualMode(_ mode: ModePlan.Mode) -> VirtualDisplayMode {
        VirtualDisplayMode(width: UInt32(mode.resolution.width), height: UInt32(mode.resolution.height),
                           refreshRate: mode.refreshRate)
    }

    // MARK: Live modes

    func modeOptions(_ id: UUID) -> [DisplayModeOption] {
        if isPreview, let config = config(id), connected[id] != nil {
            return ModePlan(config: config).modes.enumerated().map { index, mode in
                DisplayModeOption(id: Int32(index), width: mode.resolution.width, height: mode.resolution.height,
                                  scale: config.scale, refreshRate: mode.refreshRate)
            }
        }
        guard let displayID = displayID(for: id) else { return [] }
        return SystemDisplays.modeOptions(for: displayID)
    }

    func currentMode(_ id: UUID) -> DisplayModeOption? {
        if isPreview { return modeOptions(id).first }
        guard let displayID = displayID(for: id) else { return nil }
        return SystemDisplays.currentMode(for: displayID)
    }

    /// Switches the running display to another mode for this session.
    func setMode(_ option: DisplayModeOption, for id: UUID) {
        guard let displayID = displayID(for: id),
              let mode = SystemDisplays.cgMode(for: displayID, ioModeID: option.id) else { return }
        reconfigure { CGConfigureDisplayWithDisplayMode($0, displayID, mode, nil) }
        objectWillChange.send()
        scheduleRefresh()
    }

    /// Makes the running mode the one the display starts in. The running
    /// display already shows it, so when the new plan fits its framebuffer the
    /// mode settings count as applied. Other pending edits stay pending.
    func makeCurrentModeDefault(_ id: UUID) {
        guard var config = config(id), let current = currentMode(id) else { return }
        config.resolution = current.resolution
        config.hiDPI = current.isHiDPI
        config.refreshRate = current.refreshRate
        config.additionalRefreshRates.removeAll { $0 == current.refreshRate }
        config.additionalResolutions.removeAll { $0 == current.resolution }
        update(config)
        guard var entry = connected[id] else { return }
        // Start from what's running and change only the default mode, so
        // unrelated pending edits (extra sizes, rates) stay pending.
        var running = entry.applied
        running.resolution = current.resolution
        running.hiDPI = current.isHiDPI
        running.refreshRate = current.refreshRate
        running.additionalRefreshRates.removeAll { $0 == current.refreshRate }
        running.additionalResolutions.removeAll { $0 == current.resolution }
        // Only if the display really could be running that (same physical
        // shape, fits its framebuffer); otherwise it stays pending.
        if running.applyKind(comparedTo: entry.applied, framebuffer: entry.framebuffer) != .reconnect {
            entry.applied = running
            connected[id] = entry
        }
    }

    // MARK: System displays

    /// Displays that can be mirrored with `id` (everything but itself).
    func mirrorCandidates(excluding id: UUID) -> [SystemDisplay] {
        let own = displayID(for: id)
        return systemDisplays.filter { $0.id != own }
    }

    func knownName(forUUID uuid: String) -> String? { knownNames[uuid] }

    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshScheduled = false
                self?.refreshSystemDisplays()
            }
        }
    }

    func refreshSystemDisplays() {
        guard !isPreview else { return }
        var names: [CGDirectDisplayID: String] = [:]
        for (id, entry) in connected {
            names[entry.displayID] = config(id)?.name ?? entry.applied.name
        }
        let displays = SystemDisplays.online(names: names)
        for display in displays { knownNames[display.uuid] = display.name }
        systemDisplays = displays
        // A display that vanished without the termination handler firing
        // (rare) is no longer connected. An empty list means the query failed
        // (Mirage's own displays would be in it), so it proves nothing.
        guard !displays.isEmpty else { return }
        for (id, entry) in connected where entry.phase == .connected && !displays.contains(where: { $0.id == entry.displayID }) {
            handleLost(id, token: entry.token, reason: "The display went offline.")
        }
    }

    /// Self-test only: drops the display the way macOS would, leaving Mirage
    /// to notice and recover.
    func simulateSystemRemoval(_ id: UUID) {
        connected[id]?.handle?.invalidate()
        scheduleRefresh()
    }

    /// Snapshot renders only: pretend `id` is connected as display 9.
    func previewConnect(_ id: UUID, applied: DisplayConfig? = nil) {
        guard isPreview, let config = config(id) else { return }
        let plan = ModePlan(config: config)
        connected[id] = ConnectedDisplay(handle: nil, token: UUID(), displayID: 9, framebuffer: plan.maxPixels,
                                         applied: applied ?? config, phase: .connected, connectedAt: Date())
    }

    func previewSystemDisplays(_ displays: [SystemDisplay]) {
        guard isPreview else { return }
        systemDisplays = displays
        for display in displays { knownNames[display.uuid] = display.name }
    }

    func previewProblem(_ id: UUID, _ message: String) {
        guard isPreview else { return }
        problems[id] = message
    }
}

private func displayReconfigured(_ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags,
                                 _ userInfo: UnsafeMutableRawPointer?)
{
    guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
    let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated { manager.scheduleRefresh() }
    }
}
