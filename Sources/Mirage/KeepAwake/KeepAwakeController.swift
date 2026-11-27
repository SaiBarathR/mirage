import Combine
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import MirageCore

/// Holds a power-management assertion while the Keep Awake policy says so.
@MainActor
final class KeepAwakeController: ObservableObject {
    @Published private(set) var decision = KeepAwakeDecision(state: .off, displays: [])
    @Published private(set) var failure: String?

    let power: PowerSourceMonitor
    private unowned let manager: DisplayManager
    /// Snapshot renders work out the decision but never touch IOKit.
    private let dryRun: Bool
    private var assertionID = IOPMAssertionID(0)
    private var held: (level: KeepAwakeLevel, name: String)?
    private var cancellables: Set<AnyCancellable> = []

    init(manager: DisplayManager, dryRun: Bool = false) {
        self.manager = manager
        self.dryRun = dryRun
        self.power = PowerSourceMonitor(monitoring: !dryRun)
        // @Published fires before the value is stored, so look one run loop
        // turn later.
        manager.$configuration.map { _ in () }
            .merge(with: manager.$connected.map { _ in () }, manager.$scheduled.map { _ in () },
                   power.$onBattery.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.reevaluate() }
            .store(in: &cancellables)
        reevaluate()
    }

    var assertionLevel: KeepAwakeLevel? { held?.level }

    func reevaluate() {
        let active = manager.displays.compactMap { config -> KeepAwakePolicy.ActiveDisplay? in
            // A display that's reconnecting still counts, so the Mac doesn't
            // sleep in the gap while Mirage brings its screen back.
            guard manager.isActive(config.id) else { return nil }
            return KeepAwakePolicy.ActiveDisplay(name: config.name, keepsAwake: config.keepsAwake)
        }
        let decision = KeepAwakePolicy.decide(settings: manager.keepAwake, connected: active,
                                              onBattery: power.onBattery)
        if decision != self.decision { self.decision = decision }
        hold(decision.level, name: decision.assertionName)
    }

    private func hold(_ level: KeepAwakeLevel?, name: String) {
        if held?.level == level, held?.name == name { return }
        release()
        guard let level else { return }
        guard !dryRun else {
            held = (level, name)
            return
        }
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(level.assertionType as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 name as CFString, &id)
        if result == kIOReturnSuccess {
            assertionID = id
            held = (level, name)
            failure = nil
        } else {
            failure = String(format: "macOS refused the keep-awake request (error 0x%08x).", result)
        }
    }

    func release() {
        guard held != nil else { return }
        if !dryRun { IOPMAssertionRelease(assertionID) }
        assertionID = IOPMAssertionID(0)
        held = nil
    }
}

/// Watches whether the Mac runs on battery.
final class PowerSourceMonitor: ObservableObject {
    @Published private(set) var onBattery: Bool
    let hasBattery: Bool
    private var source: CFRunLoopSource?

    init(monitoring: Bool = true) {
        onBattery = Self.readOnBattery()
        hasBattery = Self.readHasBattery()
        guard monitoring else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue()
            let value = PowerSourceMonitor.readOnBattery()
            if value != monitor.onBattery { monitor.onBattery = value }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.source = source
        }
    }

    deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
    }

    static func readOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (type as String) == "Battery Power"
    }

    static func readHasBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return list.contains { source in
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                as? [String: Any] else { return false }
            return (description["Type"] as? String) == "InternalBattery"
        }
    }
}
