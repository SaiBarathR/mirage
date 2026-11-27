import Foundation

public struct ResolutionPreset: Identifiable, Hashable, Sendable {
    public var id: String { "\(category.rawValue)-\(resolution.width)x\(resolution.height)" }
    public let name: String
    public let resolution: Resolution
    public let hiDPI: Bool
    public let category: PresetCategory

    public init(_ name: String, _ width: Int, _ height: Int, hiDPI: Bool, _ category: PresetCategory) {
        self.name = name
        self.resolution = Resolution(width: width, height: height)
        self.hiDPI = hiDPI
        self.category = category
    }

    /// "1920 × 1080 · Full HD"
    public var menuTitle: String {
        name.isEmpty ? resolution.description : "\(resolution.description) · \(name)"
    }
}

public enum PresetCategory: String, CaseIterable, Sendable {
    case wide = "16:9"
    case tall = "16:10"
    case ultrawide = "Ultrawide"
    case classic = "4:3, 3:2 and Square"
    case portrait = "Portrait"
}

public enum Presets {
    /// Sizes are "looks like" sizes. The HiDPI flag is the suggested default:
    /// on for sizes a Retina panel would show, off for sizes that would need
    /// an unusually large framebuffer at 2x.
    public static let all: [ResolutionPreset] = [
        .init("HD", 1280, 720, hiDPI: true, .wide),
        .init("", 1600, 900, hiDPI: true, .wide),
        .init("Full HD", 1920, 1080, hiDPI: true, .wide),
        .init("", 2304, 1296, hiDPI: true, .wide),
        .init("QHD", 2560, 1440, hiDPI: true, .wide),
        .init("", 3008, 1692, hiDPI: true, .wide),
        .init("4K UHD", 3840, 2160, hiDPI: false, .wide),
        .init("5K", 5120, 2880, hiDPI: false, .wide),

        .init("", 1280, 800, hiDPI: true, .tall),
        .init("", 1440, 900, hiDPI: true, .tall),
        .init("", 1680, 1050, hiDPI: true, .tall),
        .init("WUXGA", 1920, 1200, hiDPI: true, .tall),
        .init("WQXGA", 2560, 1600, hiDPI: true, .tall),

        .init("UW-FHD", 2560, 1080, hiDPI: true, .ultrawide),
        .init("UW-QHD", 3440, 1440, hiDPI: true, .ultrawide),
        .init("UW4K", 3840, 1600, hiDPI: false, .ultrawide),
        .init("32:9", 5120, 1440, hiDPI: false, .ultrawide),

        .init("XGA", 1024, 768, hiDPI: true, .classic),
        .init("UXGA", 1600, 1200, hiDPI: true, .classic),
        .init("3:2", 1920, 1280, hiDPI: true, .classic),
        .init("3:2", 2160, 1440, hiDPI: true, .classic),
        .init("Square", 1440, 1440, hiDPI: true, .classic),

        .init("Tablet", 834, 1194, hiDPI: true, .portrait),
        .init("Large tablet", 1024, 1366, hiDPI: true, .portrait),
        .init("Full HD", 1080, 1920, hiDPI: true, .portrait),
        .init("QHD", 1440, 2560, hiDPI: true, .portrait),
    ]

    public static func presets(in category: PresetCategory) -> [ResolutionPreset] {
        all.filter { $0.category == category }
    }

    /// Refresh rates the editor offers.
    public static let refreshRates: [Double] = [24, 25, 30, 48, 50, 60, 72, 75, 90, 100, 120, 144, 165, 240]

    public static func refreshLabel(_ rate: Double) -> String {
        rate.rounded() == rate ? "\(Int(rate)) Hz" : String(format: "%.2f Hz", rate)
    }
}
