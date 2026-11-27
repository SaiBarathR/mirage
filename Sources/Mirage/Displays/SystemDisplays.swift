import AppKit
import CoreGraphics
import MirageCore

/// A display macOS currently knows about, physical or virtual.
struct SystemDisplay: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let uuid: String
    let name: String
    let isBuiltIn: Bool
    let isMain: Bool
    let isMirage: Bool
    let bounds: CGRect
    let pixelSize: Resolution
    /// The display this one mirrors, or 0.
    let mirrorsDisplay: CGDirectDisplayID

    var summary: String {
        var parts = ["\(Int(bounds.width)) × \(Int(bounds.height))"]
        if isMain { parts.append("main") }
        if mirrorsDisplay != 0 { parts.append("mirroring") }
        return parts.joined(separator: " · ")
    }
}

/// One mode a live display offers, as macOS lists it.
struct DisplayModeOption: Identifiable, Hashable {
    let id: Int32
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double

    var isHiDPI: Bool { pixelWidth > width }

    /// Same size, pixels and rate. The mode list keeps one entry per such
    /// mode, so the running one may carry a different macOS mode ID.
    func isSameMode(as other: DisplayModeOption?) -> Bool {
        guard let other else { return false }
        return width == other.width && height == other.height && pixelWidth == other.pixelWidth
            && pixelHeight == other.pixelHeight && abs(refreshRate - other.refreshRate) < 0.5
    }
    var resolution: Resolution { Resolution(width: width, height: height) }

    /// "1920 × 1080 HiDPI · 60 Hz"
    var title: String {
        "\(width) × \(height)\(isHiDPI ? " HiDPI" : "") · \(Presets.refreshLabel(refreshRate))"
    }

    init(_ mode: CGDisplayMode) {
        id = mode.ioDisplayModeID
        width = mode.width
        height = mode.height
        pixelWidth = mode.pixelWidth
        pixelHeight = mode.pixelHeight
        refreshRate = mode.refreshRate
    }

    init(id: Int32, width: Int, height: Int, scale: Int, refreshRate: Double) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = width * scale
        self.pixelHeight = height * scale
        self.refreshRate = refreshRate
    }
}

enum SystemDisplays {
    static func onlineIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// Every online display. `names` supplies names for displays NSScreen
    /// doesn't list (mirrors, and Mirage's own displays before AppKit catches up).
    static func online(names: [CGDirectDisplayID: String] = [:]) -> [SystemDisplay] {
        let screenNames = Dictionary(
            NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, String)? in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                else { return nil }
                return (CGDirectDisplayID(number.uint32Value), screen.localizedName)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return onlineIDs().map { id in
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let name = names[id] ?? screenNames[id] ?? (builtIn ? "Built-in Display" : "Display \(id)")
            let mode = CGDisplayCopyDisplayMode(id)
            return SystemDisplay(
                id: id,
                uuid: uuid(for: id) ?? "display-\(id)",
                name: name,
                isBuiltIn: builtIn,
                isMain: CGDisplayIsMain(id) != 0,
                isMirage: CGDisplayVendorNumber(id) == DisplayIdentity.mirageVendorID,
                bounds: CGDisplayBounds(id),
                pixelSize: Resolution(width: mode?.pixelWidth ?? 0, height: mode?.pixelHeight ?? 0),
                mirrorsDisplay: CGDisplayMirrorsDisplay(id)
            )
        }
    }

    static func uuid(for id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    static func displayID(forUUID uuid: String) -> CGDirectDisplayID? {
        onlineIDs().first { self.uuid(for: $0) == uuid }
    }

    static func isOnline(_ id: CGDirectDisplayID) -> Bool {
        onlineIDs().contains(id)
    }

    static func cgModes(for id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
    }

    /// The modes worth offering in a picker: desktop-usable, largest first,
    /// HiDPI before 1x at the same size, fastest refresh first.
    static func modeOptions(for id: CGDirectDisplayID) -> [DisplayModeOption] {
        var seen = Set<String>()
        return cgModes(for: id)
            .filter { $0.isUsableForDesktopGUI() }
            .map(DisplayModeOption.init)
            .filter { seen.insert("\($0.width)x\($0.height)x\($0.pixelWidth)@\($0.refreshRate)").inserted }
            .sorted { a, b in
                if a.width != b.width { return a.width > b.width }
                if a.height != b.height { return a.height > b.height }
                if a.isHiDPI != b.isHiDPI { return a.isHiDPI }
                return a.refreshRate > b.refreshRate
            }
    }

    static func currentMode(for id: CGDirectDisplayID) -> DisplayModeOption? {
        guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
        return DisplayModeOption(mode)
    }

    /// The live mode that matches a planned "looks like" size at `scale`.
    static func cgMode(for id: CGDirectDisplayID, matching planned: ModePlan.Mode, scale: Int) -> CGDisplayMode? {
        let candidates = cgModes(for: id).filter {
            $0.width == planned.resolution.width && $0.height == planned.resolution.height
                && $0.pixelWidth == planned.resolution.width * scale
        }
        return candidates.first { abs($0.refreshRate - planned.refreshRate) < 0.5 } ?? candidates.first
    }

    static func cgMode(for id: CGDirectDisplayID, ioModeID: Int32) -> CGDisplayMode? {
        cgModes(for: id).first { $0.ioDisplayModeID == ioModeID }
    }
}
