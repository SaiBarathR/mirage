import Foundation

public enum KeepAwakeLevel: String, Codable, CaseIterable, Sendable {
    /// Stop the displays from dimming or sleeping when idle. This also keeps
    /// the Mac itself from idle sleep.
    case display
    /// Keep the Mac running but let the displays sleep.
    case system

    public var title: String {
        switch self {
        case .display: return "Displays and Mac"
        case .system: return "Mac only"
        }
    }

    public var detail: String {
        switch self {
        case .display: return "Displays never dim or sleep when idle. The Mac stays awake too."
        case .system: return "The Mac stays awake, but displays may still sleep when idle."
        }
    }

    /// The IOKit assertion type name.
    public var assertionType: String {
        switch self {
        case .display: return "PreventUserIdleDisplaySleep"
        case .system: return "PreventUserIdleSystemSleep"
        }
    }
}

public enum KeepAwakeScope: String, Codable, CaseIterable, Sendable {
    case anyDisplay
    case chosenDisplays

    public var title: String {
        switch self {
        case .anyDisplay: return "Any virtual display"
        case .chosenDisplays: return "Only the displays chosen below"
        }
    }
}

public struct KeepAwakeSettings: Codable, Hashable, Sendable {
    /// The "prevent display sleep while a virtual display is connected" switch.
    public var enabled: Bool
    public var level: KeepAwakeLevel
    public var scope: KeepAwakeScope
    /// Let the Mac sleep normally while it runs on battery.
    public var pauseOnBattery: Bool

    public init(enabled: Bool = true, level: KeepAwakeLevel = .display, scope: KeepAwakeScope = .anyDisplay,
                pauseOnBattery: Bool = false)
    {
        self.enabled = enabled
        self.level = level
        self.scope = scope
        self.pauseOnBattery = pauseOnBattery
    }

    private enum CodingKeys: String, CodingKey { case enabled, level, scope, pauseOnBattery }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = ((try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? true
        level = (try? c.decodeIfPresent(KeepAwakeLevel.self, forKey: .level)) ?? .display
        scope = (try? c.decodeIfPresent(KeepAwakeScope.self, forKey: .scope)) ?? .anyDisplay
        pauseOnBattery = ((try? c.decodeIfPresent(Bool.self, forKey: .pauseOnBattery)) ?? nil) ?? false
    }
}

public struct KeepAwakeDecision: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case off
        case idle
        case pausedOnBattery
        case holding(KeepAwakeLevel)
    }

    public var state: State
    /// Names of the connected displays that are keeping the Mac awake.
    public var displays: [String]

    public init(state: State, displays: [String]) {
        self.state = state
        self.displays = displays
    }

    public var level: KeepAwakeLevel? {
        if case .holding(let level) = state { return level }
        return nil
    }

    public var headline: String {
        switch state {
        case .off: return "Off"
        case .idle: return "Waiting for a virtual display"
        case .pausedOnBattery: return "Paused on battery power"
        case .holding(.display): return "Keeping displays awake"
        case .holding(.system): return "Keeping the Mac awake"
        }
    }

    public var detail: String {
        switch state {
        case .off:
            return "Displays sleep on the schedule set in System Settings."
        case .idle:
            return "Starts as soon as a virtual display that counts connects."
        case .pausedOnBattery:
            return "Resumes when the Mac is plugged in."
        case .holding:
            return "For " + ListFormatter.localizedString(byJoining: displays) + "."
        }
    }

    /// The assertion name shown by `pmset -g assertions`.
    public var assertionName: String {
        let names = ListFormatter.localizedString(byJoining: displays)
        let verb = displays.count == 1 ? "is" : "are"
        switch state {
        case .holding(.display): return "Mirage is keeping displays awake while \(names) \(verb) connected"
        case .holding(.system): return "Mirage is keeping the Mac awake while \(names) \(verb) connected"
        default: return "Mirage"
        }
    }
}

public enum KeepAwakePolicy {
    public struct ActiveDisplay: Equatable, Sendable {
        public var name: String
        public var keepsAwake: Bool
        public init(name: String, keepsAwake: Bool) {
            self.name = name
            self.keepsAwake = keepsAwake
        }
    }

    public static func decide(settings: KeepAwakeSettings, connected: [ActiveDisplay], onBattery: Bool)
        -> KeepAwakeDecision
    {
        guard settings.enabled else { return KeepAwakeDecision(state: .off, displays: []) }
        let counting = connected.filter { settings.scope == .anyDisplay || $0.keepsAwake }.map(\.name)
        guard !counting.isEmpty else { return KeepAwakeDecision(state: .idle, displays: []) }
        if settings.pauseOnBattery, onBattery {
            return KeepAwakeDecision(state: .pausedOnBattery, displays: counting)
        }
        return KeepAwakeDecision(state: .holding(settings.level), displays: counting)
    }
}
