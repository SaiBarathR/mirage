import Foundation

/// A CIE 1931 xy chromaticity coordinate.
public struct Chromaticity: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// The primaries and white point a virtual display reports. macOS builds the
/// display's color profile from them.
public struct ColorPrimaries: Codable, Hashable, Sendable {
    public var red: Chromaticity
    public var green: Chromaticity
    public var blue: Chromaticity
    public var white: Chromaticity

    public init(red: Chromaticity, green: Chromaticity, blue: Chromaticity, white: Chromaticity) {
        self.red = red
        self.green = green
        self.blue = blue
        self.white = white
    }

    public static let d65 = Chromaticity(0.3127, 0.3290)

    /// Every coordinate inside the visible xy range and the white point
    /// inside the red-green-blue triangle.
    public var isPlausible: Bool {
        let points = [red, green, blue, white]
        guard points.allSatisfy({ $0.x > 0 && $0.x < 0.8 && $0.y > 0 && $0.y < 0.9 }) else { return false }
        func sign(_ p: Chromaticity, _ a: Chromaticity, _ b: Chromaticity) -> Double {
            (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
        }
        let d1 = sign(white, red, green), d2 = sign(white, green, blue), d3 = sign(white, blue, red)
        let hasNegative = d1 < 0 || d2 < 0 || d3 < 0
        let hasPositive = d1 > 0 || d2 > 0 || d3 > 0
        return !(hasNegative && hasPositive)
    }
}

public enum ColorGamut: String, Codable, CaseIterable, Sendable {
    case sRGB
    case displayP3
    case rec2020
    case adobeRGB
    case custom

    public var title: String {
        switch self {
        case .sRGB: return "sRGB"
        case .displayP3: return "Display P3"
        case .rec2020: return "Rec. 2020"
        case .adobeRGB: return "Adobe RGB"
        case .custom: return "Custom"
        }
    }

    public var detail: String {
        switch self {
        case .sRGB: return "Standard web and desktop color. The safest choice for screen sharing and streaming."
        case .displayP3: return "The wide gamut of Apple's Retina displays."
        case .rec2020: return "Ultra-wide broadcast gamut."
        case .adobeRGB: return "Wide gamut used for print and photo work."
        case .custom: return "Enter the chromaticity of each primary and the white point."
        }
    }

    /// The primaries for a named gamut; `nil` for `.custom`.
    public var primaries: ColorPrimaries? {
        switch self {
        case .sRGB:
            return ColorPrimaries(red: .init(0.640, 0.330), green: .init(0.300, 0.600),
                                  blue: .init(0.150, 0.060), white: ColorPrimaries.d65)
        case .displayP3:
            return ColorPrimaries(red: .init(0.680, 0.320), green: .init(0.265, 0.690),
                                  blue: .init(0.150, 0.060), white: ColorPrimaries.d65)
        case .rec2020:
            return ColorPrimaries(red: .init(0.708, 0.292), green: .init(0.170, 0.797),
                                  blue: .init(0.131, 0.046), white: ColorPrimaries.d65)
        case .adobeRGB:
            return ColorPrimaries(red: .init(0.640, 0.330), green: .init(0.210, 0.710),
                                  blue: .init(0.150, 0.060), white: ColorPrimaries.d65)
        case .custom:
            return nil
        }
    }
}
