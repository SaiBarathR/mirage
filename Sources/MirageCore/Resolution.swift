import Foundation

/// A display size in points (the "looks like" size). With HiDPI on, the
/// display renders it at twice the pixels in each direction.
public struct Resolution: Codable, Hashable, Sendable, Comparable, CustomStringConvertible {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// Far above any real display, small enough that `area` and 2x scaling
    /// can't overflow.
    public static let maxDimension = 100_000
    public var clamped: Resolution {
        Resolution(width: min(max(width, 0), Self.maxDimension), height: min(max(height, 0), Self.maxDimension))
    }

    public var area: Int { width * height }
    public var isPortrait: Bool { height > width }
    public var swapped: Resolution { Resolution(width: height, height: width) }
    public var aspectRatio: Double { height == 0 ? 0 : Double(width) / Double(height) }

    /// "1920 × 1080"
    public var description: String { "\(width) × \(height)" }

    public func scaled(by factor: Int) -> Resolution {
        Resolution(width: width * factor, height: height * factor)
    }

    /// The same shape with the long side swapped onto the requested axis.
    public func oriented(_ orientation: Orientation) -> Resolution {
        switch orientation {
        case .landscape: return isPortrait ? swapped : self
        case .portrait: return isPortrait || width == height ? self : swapped
        }
    }

    public static func < (lhs: Resolution, rhs: Resolution) -> Bool {
        lhs.area != rhs.area ? lhs.area < rhs.area : lhs.width < rhs.width
    }

    /// A short aspect-ratio label such as "16:9", "21:9" or "9:16".
    public var aspectLabel: String {
        guard width > 0, height > 0 else { return "–" }
        let long = Double(max(width, height)), short = Double(min(width, height))
        let ratio = long / short
        // Marketing names for ratios that don't reduce to small numbers
        // (3440 × 1440 is 43:18, 2560 × 1080 is 64:27, 1366 × 768 is ≈16:9).
        let named: [(ratio: Double, long: String, short: String)] = [
            (1.0, "1", "1"), (1.25, "5", "4"), (4.0 / 3.0, "4", "3"), (1.5, "3", "2"),
            (1.6, "16", "10"), (5.0 / 3.0, "5", "3"), (16.0 / 9.0, "16", "9"), (2.0, "2", "1"),
            (19.5 / 9.0, "19.5", "9"), (64.0 / 27.0, "21", "9"), (43.0 / 18.0, "21", "9"),
            (2.4, "21", "9"), (32.0 / 9.0, "32", "9"),
        ]
        if let match = named.first(where: { abs($0.ratio - ratio) / ratio < 0.012 }) {
            return isPortrait ? "\(match.short):\(match.long)" : "\(match.long):\(match.short)"
        }
        let divisor = Self.gcd(width, height)
        let w = width / divisor, h = height / divisor
        if max(w, h) <= 40 { return "\(w):\(h)" }
        return isPortrait ? "1:\(Self.trim(ratio, digits: 2))" : "\(Self.trim(ratio, digits: 2)):1"
    }

    static func gcd(_ a: Int, _ b: Int) -> Int {
        var a = abs(a), b = abs(b)
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }

    static func trim(_ value: Double, digits: Int = 1) -> String {
        let text = String(format: "%.\(digits)f", value)
        var trimmed = text
        while trimmed.contains("."), trimmed.hasSuffix("0") { trimmed.removeLast() }
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed
    }
}

public enum Orientation: String, Codable, CaseIterable, Sendable {
    case landscape
    case portrait

    public var title: String {
        switch self {
        case .landscape: return "Landscape"
        case .portrait: return "Portrait"
        }
    }
}
