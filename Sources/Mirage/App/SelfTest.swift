import AppKit
import CVirtualDisplay
import IOKit.pwr_mgt
import MirageCore

/// `Mirage --selftest`: exercises the real virtual-display path end to end.
/// It uses a throwaway settings file, so the user's displays are untouched.
@MainActor
enum SelfTest {
    static func run(arrangement: Bool = false) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            let passed = arrangement ? await performArrangement() : await perform()
            exit(passed ? 0 : 1)
        }
        app.run()
    }

    private static var failures = 0

    private static func check(_ condition: Bool, _ message: String) {
        print((condition ? "PASS  " : "FAIL  ") + message)
        if !condition { failures += 1 }
    }

    private static func wait(_ seconds: Double = 5, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    static func perform() async -> Bool {
        check(VirtualDisplay.isAvailable, "macOS offers the private virtual display API")
        guard VirtualDisplay.isAvailable else { return false }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mirage-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("configuration.json"))

        let original = DisplayConfig(
            name: "Mirage Self-Test",
            resolution: Resolution(width: 1280, height: 720),
            hiDPI: true,
            refreshRate: 60,
            additionalRefreshRates: [30],
            includeScaledModes: true,
            connectAtLaunch: false
        )
        let id = original.id
        let manager = DisplayManager(store: store, configuration: MirageConfiguration(displays: [original]))
        let keepAwake = KeepAwakeController(manager: manager)

        // Connect
        manager.connect(id)
        let connected = await wait(6) { manager.phase(id) == .connected }
        check(connected, "connects (\(manager.problems[id] ?? "no problem reported"))")
        guard connected, let displayID = manager.displayID(for: id) else {
            manager.disconnectAll()
            return false
        }
        check(SystemDisplays.isOnline(displayID), "display \(displayID) is online")
        let current = SystemDisplays.currentMode(for: displayID)
        check(current?.width == 1280 && current?.height == 720 && current?.pixelWidth == 2560
              && current.map { abs($0.refreshRate - 60) < 0.5 } == true,
              "starts in 1280 × 720 HiDPI at 60 Hz (got \(current?.title ?? "nothing"), \(current?.pixelWidth ?? 0) px wide)")
        let options = manager.modeOptions(id)
        check(options.contains { $0.width == 960 && $0.height == 540 && $0.isHiDPI },
              "offers the scaled 960 × 540 HiDPI size (\(options.count) modes)")
        check(options.contains { $0.width == 1280 && $0.height == 720 && abs($0.refreshRate - 30) < 0.5 },
              "offers 1280 × 720 at 30 Hz")
        check(CGDisplayVendorNumber(displayID) == original.vendorID
              && CGDisplayModelNumber(displayID) == original.productID
              && CGDisplaySerialNumber(displayID) == original.serialNumber,
              "reports its vendor, product and serial number")
        let mm = CGDisplayScreenSize(displayID)
        let expected = PhysicalSize.millimeters(diagonalInches: original.diagonalInches, resolution: original.resolution)
        check(abs(mm.width - expected.width) < 2 && abs(mm.height - expected.height) < 2,
              "reports its physical size (\(Int(mm.width)) × \(Int(mm.height)) mm)")
        _ = await wait(2) { manager.systemDisplays.contains { $0.id == displayID } }
        check(manager.systemDisplays.contains { $0.id == displayID && $0.isMirage && $0.name == original.name },
              "shows in the display list under its name")

        // Keep Awake
        await settle(0.2)
        keepAwake.reevaluate()
        check(keepAwake.decision.level == .display, "Keep Awake holds while the display is connected")
        check(assertionExists(type: KeepAwakeLevel.display.assertionType, nameContaining: original.name),
              "IOKit lists Mirage's PreventUserIdleDisplaySleep assertion")

        // A live mode change, without reconnecting
        var edited = manager.config(id)!
        edited.refreshRate = 30
        edited.additionalRefreshRates = [60]
        manager.update(edited)
        check(manager.pendingApply(id) == .modes, "a refresh-rate change applies without reconnecting")
        manager.applyChanges(id)
        _ = await wait(6) { manager.phase(id) == .connected }
        await settle(0.4)
        let afterRate = SystemDisplays.currentMode(for: displayID)
        check(manager.displayID(for: id) == displayID && afterRate.map { abs($0.refreshRate - 30) < 0.5 } == true,
              "switches to 30 Hz on the same display (got \(afterRate?.title ?? "nothing"))")

        // Placement moves only the new display; nothing else in the
        // arrangement is touched.
        let mainBefore = CGDisplayBounds(CGMainDisplayID())
        let mainID = CGMainDisplayID()
        edited = manager.config(id)!
        edited.placement = .belowMain
        manager.update(edited)
        check(manager.pendingApply(id) == .arrangement, "a placement change is an arrangement change")
        manager.applyChanges(id)
        await settle(0.6)
        let placed = CGDisplayBounds(displayID)
        check(abs(placed.minY - mainBefore.maxY) < 1 && CGMainDisplayID() == mainID
              && CGDisplayBounds(mainID) == mainBefore,
              "Below the main display puts it under the main display, which stays put (at \(Int(placed.minX)), \(Int(placed.minY)))")

        // Picking a mode for this session
        if let smaller = manager.modeOptions(id).first(where: { $0.width == 960 && $0.height == 540 && $0.isHiDPI }) {
            manager.setMode(smaller, for: id)
            await settle(0.5)
            check(SystemDisplays.currentMode(for: displayID)?.width == 960, "switches to another mode live")
            manager.makeCurrentModeDefault(id)
            check(manager.config(id)?.resolution == Resolution(width: 960, height: 540)
                  && manager.pendingApply(id) == .none,
                  "Make Default saves the running mode without needing to re-apply")
        } else {
            check(false, "switches to another mode live (no 960 × 540 HiDPI mode)")
        }

        // A change that needs a new display
        edited = manager.config(id)!
        edited.name = "Mirage Self-Test Renamed"
        manager.update(edited)
        check(manager.pendingApply(id) == .reconnect, "renaming needs a reconnect")
        manager.applyChanges(id)
        let reconnected = await wait(8) {
            manager.phase(id) == .connected && manager.displayID(for: id).map(SystemDisplays.isOnline) == true
        }
        check(reconnected, "reconnects with the new name (\(manager.problems[id] ?? "no problem reported"))")

        // Recovery when macOS takes the display away
        manager.simulateSystemRemoval(id)
        let noticed = await wait(3) { manager.phase(id) != .connected || manager.problems[id] != nil }
        let recovered = await wait(10) {
            manager.phase(id) == .connected && manager.problems[id] == nil
                && manager.displayID(for: id).map(SystemDisplays.isOnline) == true
        }
        check(noticed && recovered, "comes back by itself after macOS removes it")

        // A quick off-and-on waits out the cooldown instead of racing WindowServer
        manager.disconnect(id)
        manager.connect(id)
        check(manager.isActive(id) && !manager.isConnected(id) && manager.phase(id) == .connecting,
              "reconnecting straight after disconnecting waits for the cooldown")
        let back = await wait(6) { manager.phase(id) == .connected }
        check(back, "then connects")

        // Turning it off during the cooldown cancels the pending connect
        manager.disconnect(id)
        manager.connect(id)
        manager.disconnect(id)
        await settle(1.5)
        check(!manager.isActive(id), "disconnecting during the cooldown cancels the pending connect")
        manager.connect(id)
        _ = await wait(6) { manager.phase(id) == .connected }
        let newID = manager.displayID(for: id) ?? 0

        // Disconnect
        manager.disconnect(id)
        let gone = await wait(5) { !SystemDisplays.isOnline(newID) }
        check(gone, "disconnecting removes the display")
        await settle(0.2)
        keepAwake.reevaluate()
        check(keepAwake.decision.level == nil
              && !assertionExists(type: KeepAwakeLevel.display.assertionType, nameContaining: "Mirage Self-Test"),
              "Keep Awake lets go once no virtual display is connected")

        print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check\(failures == 1 ? "" : "s") failed.")
        return failures == 0
    }

    /// `Mirage --selftest-arrangement`: mirroring both ways and the main
    /// display, using two temporary displays. Mirroring involves only those
    /// two; "make main" briefly takes main from the current main display and
    /// hands it back. The run checks that every other display ends up where
    /// it started.
    static func performArrangement() async -> Bool {
        check(VirtualDisplay.isAvailable, "macOS offers the private virtual display API")
        guard VirtualDisplay.isAvailable else { return false }

        let others = SystemDisplays.onlineIDs()
        let before = Dictionary(uniqueKeysWithValues: others.map { ($0, CGDisplayBounds($0)) })
        let originalMain = CGMainDisplayID()

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mirage-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("configuration.json"))
        func display(_ name: String) -> DisplayConfig {
            DisplayConfig(name: name, resolution: Resolution(width: 1280, height: 720), hiDPI: true,
                          includeScaledModes: false, connectAtLaunch: false)
        }
        let a = display("Mirage Test A"), b = display("Mirage Test B")
        let manager = DisplayManager(store: store, configuration: MirageConfiguration(displays: [a, b]))

        func apply(_ id: UUID, _ change: (inout DisplayConfig) -> Void) async -> ApplyKind {
            var config = manager.config(id)!
            change(&config)
            manager.update(config)
            let kind = manager.pendingApply(id)
            manager.applyChanges(id)
            _ = await wait(6) { manager.phase(id) == .connected }
            await settle(1.0)
            return kind
        }

        manager.connect(a.id)
        manager.connect(b.id)
        let up = await wait(8) { manager.phase(a.id) == .connected && manager.phase(b.id) == .connected }
        check(up, "connects two temporary displays")
        guard up, var aID = manager.displayID(for: a.id), let bID = manager.displayID(for: b.id),
              let bUUID = SystemDisplays.uuid(for: bID)
        else {
            manager.disconnectAll()
            return false
        }

        // A shows B's picture, then stops
        var kind = await apply(a.id) { $0.mirror = MirrorSetting(kind: .mirrorsTarget, targetUUID: bUUID, targetName: b.name) }
        check(kind == .arrangement, "turning on mirroring is an arrangement change")
        check(CGDisplayMirrorsDisplay(aID) == bID, "Show another display here: A mirrors B")
        _ = await apply(a.id) { $0.mirror = .off }
        check(CGDisplayMirrorsDisplay(aID) == kCGNullDirectDisplay && CGDisplayMirrorsDisplay(bID) == kCGNullDirectDisplay,
              "turning mirroring off gives A its own picture back")

        // B shows A's picture; disconnecting A gives B its own back
        _ = await apply(a.id) { $0.mirror = MirrorSetting(kind: .targetMirrorsThis, targetUUID: bUUID, targetName: b.name) }
        check(CGDisplayMirrorsDisplay(bID) == aID, "Show this display on another: B mirrors A")
        manager.disconnect(a.id)
        _ = await wait(5) { !SystemDisplays.isOnline(aID) }
        await settle(0.8)
        check(SystemDisplays.isOnline(bID) && CGDisplayMirrorsDisplay(bID) == kCGNullDirectDisplay,
              "disconnecting A leaves B on, showing its own picture")

        // Main display, and handing it back
        var reset = manager.config(a.id)!
        reset.mirror = .off
        manager.update(reset)
        manager.connect(a.id)
        _ = await wait(8) { manager.phase(a.id) == .connected }
        await settle(0.5)
        aID = manager.displayID(for: a.id) ?? 0
        let gap = CGDisplayBounds(others.first { $0 != originalMain } ?? originalMain).origin
        let mainOrigin = CGDisplayBounds(originalMain).origin
        kind = await apply(a.id) { $0.becomesMainDisplay = true }
        check(kind == .arrangement, "making a display main is an arrangement change")
        check(CGMainDisplayID() == aID, "Make this the main display: A is main")
        if let other = others.first(where: { $0 != originalMain }) {
            let nowMain = CGDisplayBounds(originalMain).origin, nowOther = CGDisplayBounds(other).origin
            check(nowOther.x - nowMain.x == gap.x - mainOrigin.x && nowOther.y - nowMain.y == gap.y - mainOrigin.y,
                  "the other displays keep their arrangement while A is main")
        }
        _ = await apply(a.id) { $0.becomesMainDisplay = false }
        check(CGMainDisplayID() == originalMain, "turning it off hands main back to the display that had it")

        // A display that mirrors another can't also be main
        var invalid = manager.config(a.id)!
        invalid.mirror = MirrorSetting(kind: .mirrorsTarget, targetUUID: bUUID)
        invalid.becomesMainDisplay = true
        manager.update(invalid)
        manager.applyChanges(a.id)
        await settle(0.5)
        check(manager.problems[a.id] != nil && CGMainDisplayID() == originalMain
              && CGDisplayMirrorsDisplay(aID) == kCGNullDirectDisplay,
              "mirroring another display and being main together is refused")

        // Clean up and confirm nothing else moved
        manager.disconnectAll()
        _ = await wait(5) { !SystemDisplays.isOnline(aID) && !SystemDisplays.isOnline(bID) }
        await settle(1.0)
        if CGMainDisplayID() != originalMain {
            // Safety net: put the original main back at the origin.
            var transaction: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&transaction) == .success, let transaction {
                let offset = CGDisplayBounds(originalMain).origin
                for id in SystemDisplays.onlineIDs() {
                    let origin = CGDisplayBounds(id).origin
                    CGConfigureDisplayOrigin(transaction, id, Int32(origin.x - offset.x), Int32(origin.y - offset.y))
                }
                CGCompleteDisplayConfiguration(transaction, .forSession)
            }
        }
        let restored = others.allSatisfy { id in
            !SystemDisplays.isOnline(id) || CGDisplayBounds(id) == before[id]
        }
        check(CGMainDisplayID() == originalMain && restored,
              "every other display is back where it started, and the same display is main")

        print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check\(failures == 1 ? "" : "s") failed.")
        return failures == 0
    }

    static func assertionExists(type: String, nameContaining name: String) -> Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return false }
        let pid = NSNumber(value: ProcessInfo.processInfo.processIdentifier)
        return (byProcess[pid] ?? []).contains { assertion in
            (assertion["AssertType"] as? String) == type
                && ((assertion["AssertName"] as? String)?.contains(name) ?? false)
        }
    }
}
