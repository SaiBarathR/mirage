import Foundation

/// Everything Mirage saves.
public struct MirageConfiguration: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var displays: [DisplayConfig]
    public var keepAwake: KeepAwakeSettings
    /// Set once the first-run window has been shown.
    public var hasLaunchedBefore: Bool
    /// The login-item hint in the sidebar was dismissed.
    public var dismissedLoginHint: Bool

    public init(displays: [DisplayConfig] = [], keepAwake: KeepAwakeSettings = KeepAwakeSettings(),
                hasLaunchedBefore: Bool = false, dismissedLoginHint: Bool = false)
    {
        self.version = Self.currentVersion
        self.displays = displays
        self.keepAwake = keepAwake
        self.hasLaunchedBefore = hasLaunchedBefore
        self.dismissedLoginHint = dismissedLoginHint
    }

    private enum CodingKeys: String, CodingKey { case version, displays, keepAwake, hasLaunchedBefore, dismissedLoginHint }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = ((try? c.decodeIfPresent(Int.self, forKey: .version)) ?? nil) ?? Self.currentVersion
        // An entry that isn't a display at all is skipped; the rest still
        // load. (A "displays" value that isn't a list throws, so the file is
        // moved aside rather than overwritten.)
        displays = try c.decodeIfPresent([LossyDisplay].self, forKey: .displays)?.compactMap(\.config) ?? []
        keepAwake = ((try? c.decodeIfPresent(KeepAwakeSettings.self, forKey: .keepAwake)) ?? nil) ?? KeepAwakeSettings()
        hasLaunchedBefore = ((try? c.decodeIfPresent(Bool.self, forKey: .hasLaunchedBefore)) ?? nil) ?? true
        dismissedLoginHint = ((try? c.decodeIfPresent(Bool.self, forKey: .dismissedLoginHint)) ?? nil) ?? false
    }

    private struct LossyDisplay: Decodable {
        let config: DisplayConfig?
        init(from decoder: Decoder) throws { config = try? DisplayConfig(from: decoder) }
    }
}

/// Reads and writes the configuration as JSON.
public final class ConfigStore: @unchecked Sendable {
    public let fileURL: URL
    /// Set when an unreadable file couldn't be moved aside; `save` then
    /// refuses rather than replace it.
    public private(set) var isSaveBlocked = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/Mirage/configuration.json`, or the
    /// directory in `MIRAGE_CONFIG_DIR` when set (tests and snapshots use it
    /// so they never touch the real file).
    public static func defaultStore(environment: [String: String] = ProcessInfo.processInfo.environment) -> ConfigStore {
        let directory: URL
        if let override = environment["MIRAGE_CONFIG_DIR"], !override.isEmpty {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            directory = support.appendingPathComponent("Mirage", isDirectory: true)
        }
        return ConfigStore(fileURL: directory.appendingPathComponent("configuration.json"))
    }

    public enum LoadResult: Equatable {
        case loaded(MirageConfiguration)
        /// No file yet: the first launch.
        case fresh(MirageConfiguration)
        /// The file was unreadable and was moved aside to `backup`. When it
        /// couldn't be moved, `backup` is nil and saving stays blocked so the
        /// file isn't overwritten.
        case recovered(MirageConfiguration, backup: URL?)
    }

    public func load() -> LoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .fresh(MirageConfiguration()) }
        do {
            let data = try Data(contentsOf: fileURL)
            let configuration = try JSONDecoder().decode(MirageConfiguration.self, from: data)
            return .loaded(configuration)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("configuration-unreadable-\(stamp).json")
            var configuration = MirageConfiguration()
            configuration.hasLaunchedBefore = true
            do {
                try FileManager.default.moveItem(at: fileURL, to: backup)
                return .recovered(configuration, backup: backup)
            } catch {
                isSaveBlocked = true
                return .recovered(configuration, backup: nil)
            }
        }
    }

    public func save(_ configuration: MirageConfiguration) throws {
        guard !isSaveBlocked else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: fileURL.path]) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)
        try data.write(to: fileURL, options: .atomic)
    }
}
