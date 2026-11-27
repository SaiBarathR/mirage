import CoreGraphics
import Foundation

/// Where a new virtual display goes relative to the main display.
public enum Placement: String, Codable, CaseIterable, Sendable {
    /// Leave it to macOS, which remembers where each display identity was last.
    case automatic
    case rightOfMain
    case leftOfMain
    case aboveMain
    case belowMain

    public var title: String {
        switch self {
        case .automatic: return "Where macOS last put it"
        case .rightOfMain: return "Right of the main display"
        case .leftOfMain: return "Left of the main display"
        case .aboveMain: return "Above the main display"
        case .belowMain: return "Below the main display"
        }
    }

    /// The top-left corner (global display coordinates, y down) for a
    /// display of `size` points next to `main`. `nil` for `.automatic`.
    public func origin(size: CGSize, main: CGRect) -> CGPoint? {
        switch self {
        case .automatic: return nil
        case .rightOfMain: return CGPoint(x: main.maxX, y: main.minY)
        case .leftOfMain: return CGPoint(x: main.minX - size.width, y: main.minY)
        case .aboveMain: return CGPoint(x: main.minX, y: main.minY - size.height)
        case .belowMain: return CGPoint(x: main.minX, y: main.maxY)
        }
    }
}

public enum MirrorKind: String, Codable, CaseIterable, Sendable {
    case off
    /// The virtual display shows another display's picture.
    case mirrorsTarget
    /// Another display (usually a physical one) shows the virtual display's
    /// picture. This is how a monitor gets HiDPI or a custom resolution.
    case targetMirrorsThis

    public var title: String {
        switch self {
        case .off: return "Off"
        case .mirrorsTarget: return "Show another display here"
        case .targetMirrorsThis: return "Show this display on another"
        }
    }
}

public struct MirrorSetting: Codable, Hashable, Sendable {
    public var kind: MirrorKind
    /// ColorSync UUID of the other display, stable across reboots.
    public var targetUUID: String?
    /// Last known name of the other display, for showing while it's offline.
    public var targetName: String?

    public init(kind: MirrorKind = .off, targetUUID: String? = nil, targetName: String? = nil) {
        self.kind = kind
        self.targetUUID = targetUUID
        self.targetName = targetName
    }

    public static let off = MirrorSetting()
    public var isActive: Bool { kind != .off && targetUUID != nil }
}

/// The saved description of one virtual display.
public struct DisplayConfig: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String

    // Modes
    /// The default mode's "looks like" size. Its orientation decides whether
    /// the display is landscape or portrait.
    public var resolution: Resolution
    public var hiDPI: Bool
    public var refreshRate: Double
    public var additionalRefreshRates: [Double]
    public var additionalResolutions: [Resolution]
    /// Also offer smaller and larger sizes of the same shape, so the display
    /// can be rescaled from System Settings like a real panel.
    public var includeScaledModes: Bool

    // Hardware description
    public var diagonalInches: Double
    public var colorGamut: ColorGamut
    public var customPrimaries: ColorPrimaries
    public var vendorID: UInt32
    public var productID: UInt32
    public var serialNumber: UInt32

    // Behaviour
    public var connectAtLaunch: Bool
    public var placement: Placement
    public var mirror: MirrorSetting
    public var becomesMainDisplay: Bool
    /// Counts toward Keep Awake when it is limited to chosen displays.
    public var keepsAwake: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Virtual Display",
        resolution: Resolution = Resolution(width: 1920, height: 1080),
        hiDPI: Bool = true,
        refreshRate: Double = 60,
        additionalRefreshRates: [Double] = [],
        additionalResolutions: [Resolution] = [],
        includeScaledModes: Bool = true,
        diagonalInches: Double? = nil,
        colorGamut: ColorGamut = .sRGB,
        customPrimaries: ColorPrimaries? = nil,
        identity: DisplayIdentity = .random(),
        connectAtLaunch: Bool = true,
        placement: Placement = .automatic,
        mirror: MirrorSetting = .off,
        becomesMainDisplay: Bool = false,
        keepsAwake: Bool = true
    ) {
        self.id = id
        self.name = name
        self.resolution = resolution
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
        self.additionalRefreshRates = additionalRefreshRates
        self.additionalResolutions = additionalResolutions
        self.includeScaledModes = includeScaledModes
        self.diagonalInches = diagonalInches ?? PhysicalSize.typicalDiagonal(for: resolution)
        self.colorGamut = colorGamut
        self.customPrimaries = customPrimaries ?? ColorGamut.sRGB.primaries!
        self.vendorID = identity.vendorID
        self.productID = identity.productID
        self.serialNumber = identity.serialNumber
        self.connectAtLaunch = connectAtLaunch
        self.placement = placement
        self.mirror = mirror
        self.becomesMainDisplay = becomesMainDisplay
        self.keepsAwake = keepsAwake
    }

    public var identity: DisplayIdentity {
        get { DisplayIdentity(vendorID: vendorID, productID: productID, serialNumber: serialNumber) }
        set {
            vendorID = newValue.vendorID
            productID = newValue.productID
            serialNumber = newValue.serialNumber
        }
    }

    public var orientation: Orientation {
        get { resolution.isPortrait ? .portrait : .landscape }
        set {
            guard newValue != orientation else { return }
            resolution = resolution.swapped
            additionalResolutions = additionalResolutions.map(\.swapped)
        }
    }

    public var scale: Int { hiDPI ? 2 : 1 }
    public var pixelSize: Resolution { resolution.scaled(by: scale) }

    /// The primaries actually reported to macOS.
    public var effectivePrimaries: ColorPrimaries {
        colorGamut.primaries ?? customPrimaries
    }

    public var allRefreshRates: [Double] {
        var seen = Set<Double>()
        return ([refreshRate] + additionalRefreshRates.sorted(by: >)).filter { seen.insert($0).inserted }
    }

    /// "1920 × 1080 HiDPI · 60 Hz"
    public var summary: String {
        "\(resolution)\(hiDPI ? " HiDPI" : "") · \(Presets.refreshLabel(refreshRate))"
    }

    // MARK: Codable with defaults, so older or hand-edited files still load.

    private enum CodingKeys: String, CodingKey {
        case id, name, resolution, hiDPI, refreshRate, additionalRefreshRates, additionalResolutions
        case includeScaledModes, diagonalInches, colorGamut, customPrimaries, vendorID, productID
        case serialNumber, connectAtLaunch, placement, mirror, becomesMainDisplay, keepsAwake
    }

    /// Each field falls back to its default on its own, so one bad value
    /// (a hand edit, an older version) doesn't lose the whole display.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = DisplayConfig()
        func value<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? {
            (try? c.decodeIfPresent(type, forKey: key)) ?? nil
        }
        id = value(UUID.self, .id) ?? UUID()
        name = value(String.self, .name) ?? fallback.name
        resolution = (value(Resolution.self, .resolution) ?? fallback.resolution).clamped
        hiDPI = value(Bool.self, .hiDPI) ?? fallback.hiDPI
        refreshRate = value(Double.self, .refreshRate) ?? fallback.refreshRate
        additionalRefreshRates = value([Double].self, .additionalRefreshRates) ?? []
        additionalResolutions = (value([Resolution].self, .additionalResolutions) ?? []).map(\.clamped)
        includeScaledModes = value(Bool.self, .includeScaledModes) ?? fallback.includeScaledModes
        diagonalInches = value(Double.self, .diagonalInches) ?? PhysicalSize.typicalDiagonal(for: resolution)
        colorGamut = value(ColorGamut.self, .colorGamut) ?? .sRGB
        customPrimaries = value(ColorPrimaries.self, .customPrimaries) ?? fallback.customPrimaries
        vendorID = value(UInt32.self, .vendorID) ?? fallback.vendorID
        productID = value(UInt32.self, .productID) ?? fallback.productID
        serialNumber = value(UInt32.self, .serialNumber) ?? fallback.serialNumber
        connectAtLaunch = value(Bool.self, .connectAtLaunch) ?? fallback.connectAtLaunch
        placement = value(Placement.self, .placement) ?? .automatic
        mirror = value(MirrorSetting.self, .mirror) ?? .off
        becomesMainDisplay = value(Bool.self, .becomesMainDisplay) ?? false
        keepsAwake = value(Bool.self, .keepsAwake) ?? true
    }

    /// Dimensions kept in a range where size arithmetic can't overflow.
    public var sanitized: DisplayConfig {
        var copy = self
        copy.resolution = resolution.clamped
        copy.additionalResolutions = additionalResolutions.map(\.clamped)
        return copy
    }

    /// A copy with a new id and identity, so both can be connected at once.
    public func duplicated() -> DisplayConfig {
        var copy = self
        copy.id = UUID()
        copy.name = name + " Copy"
        copy.identity = .random()
        copy.becomesMainDisplay = false
        copy.mirror = .off
        return copy
    }
}

/// The EDID-style identity macOS keys a display's saved arrangement, mode and
/// color profile on.
public struct DisplayIdentity: Codable, Hashable, Sendable {
    public var vendorID: UInt32
    public var productID: UInt32
    public var serialNumber: UInt32

    public init(vendorID: UInt32, productID: UInt32, serialNumber: UInt32) {
        self.vendorID = vendorID
        self.productID = productID
        self.serialNumber = serialNumber
    }

    /// The three-letter PNP manufacturer code "MRG", packed the way EDID does
    /// (five bits per letter, A = 1).
    public static let mirageVendorID: UInt32 = pnpCode("MRG")!

    public static func pnpCode(_ letters: String) -> UInt32? {
        let scalars = Array(letters.uppercased().unicodeScalars)
        guard scalars.count == 3 else { return nil }
        var value: UInt32 = 0
        for scalar in scalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            value = (value << 5) | (scalar.value - 64)
        }
        return value
    }

    public static func pnpLetters(_ vendorID: UInt32) -> String? {
        guard vendorID <= 0x7FFF else { return nil }
        let letters = [(vendorID >> 10) & 0x1F, (vendorID >> 5) & 0x1F, vendorID & 0x1F]
        guard letters.allSatisfy({ $0 >= 1 && $0 <= 26 }) else { return nil }
        return String(String.UnicodeScalarView(letters.compactMap { Unicode.Scalar($0 + 64) }))
    }

    public static func random() -> DisplayIdentity {
        DisplayIdentity(
            vendorID: mirageVendorID,
            productID: UInt32.random(in: 0x1000...0xEFFF),
            serialNumber: UInt32.random(in: 0x1000_0000...0xEFFF_FFFF)
        )
    }
}

public enum PhysicalSize {
    /// Points per inch of a typical desktop panel at its "looks like" size.
    /// A 27-inch 5K panel looks like 2560 × 1440 at about 109 points per inch.
    public static let typicalPointsPerInch = 109.0

    public static func typicalDiagonal(for resolution: Resolution) -> Double {
        let diagonal = hypot(Double(resolution.width), Double(resolution.height)) / typicalPointsPerInch
        return (diagonal * 10).rounded() / 10
    }

    /// Width and height in millimetres of a panel of `diagonalInches` with the
    /// shape of `resolution`.
    public static func millimeters(diagonalInches: Double, resolution: Resolution) -> CGSize {
        let w = Double(resolution.width), h = Double(resolution.height)
        let diagonal = hypot(w, h)
        guard diagonal > 0, diagonalInches > 0 else { return .zero }
        let mm = diagonalInches * 25.4
        return CGSize(width: mm * w / diagonal, height: mm * h / diagonal)
    }

    /// Pixels per inch along the diagonal.
    public static func pixelsPerInch(pixels: Resolution, diagonalInches: Double) -> Double {
        guard diagonalInches > 0 else { return 0 }
        return hypot(Double(pixels.width), Double(pixels.height)) / diagonalInches
    }
}
