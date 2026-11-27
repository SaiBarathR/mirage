import Foundation

/// What a config turns into: the modes registered with the system, the
/// framebuffer limits, and the mode to switch to once the display is up.
public struct ModePlan: Equatable, Sendable {
    public struct Mode: Hashable, Sendable {
        /// "Looks like" size in points.
        public var resolution: Resolution
        public var refreshRate: Double

        public init(resolution: Resolution, refreshRate: Double) {
            self.resolution = resolution
            self.refreshRate = refreshRate
        }
    }

    /// The default mode comes first, which is also what macOS falls back to
    /// when the settings are re-applied.
    public var modes: [Mode]
    public var sizes: [Resolution]
    public var hiDPI: Bool
    public var scale: Int
    public var maxPixels: Resolution
    public var preferred: Mode

    /// Hard ceiling on either framebuffer dimension.
    public static let maxPixelDimension = 16_384
    /// Above this, a 2x framebuffer gets expensive; scaled sizes stop here.
    public static let comfortablePixelDimension = 8_192
    public static let minimumDimension = 320

    /// Fractions of the default size offered when scaled modes are on.
    static let scaledFactors: [Double] = [0.5, 0.625, 0.75, 0.875, 1.125, 1.25, 1.5]

    public init(config: DisplayConfig) {
        let scale = config.scale
        let base = config.resolution
        var sizes: [Resolution] = [base]
        sizes.append(contentsOf: config.additionalResolutions)
        if config.includeScaledModes {
            sizes.append(contentsOf: Self.scaledSizes(of: base, scale: scale))
        }
        // Keep the first occurrence of each size; the default stays first.
        var seen = Set<Resolution>()
        sizes = sizes.filter { size in
            size.width >= Self.minimumDimension && size.height >= Self.minimumDimension
                && seen.insert(size).inserted
        }
        let others = sizes.dropFirst().sorted(by: >)
        sizes = [base] + others

        let rates = config.allRefreshRates
        var modes: [Mode] = []
        for size in sizes {
            for rate in rates {
                modes.append(Mode(resolution: size, refreshRate: rate))
            }
        }

        let maxWidth = sizes.map(\.width).max() ?? base.width
        let maxHeight = sizes.map(\.height).max() ?? base.height
        self.modes = modes
        self.sizes = sizes
        self.hiDPI = config.hiDPI
        self.scale = scale
        self.maxPixels = Resolution(width: maxWidth * scale, height: maxHeight * scale)
        self.preferred = Mode(resolution: base, refreshRate: config.refreshRate)
    }

    /// Same-shape sizes around `base`, with the long side on a multiple of 8
    /// and the short side rounded to the exact shape (1200 × 675, as macOS's
    /// own scaled sizes do, so the mode list has no near-duplicates), that
    /// fit a comfortable framebuffer.
    static func scaledSizes(of base: Resolution, scale: Int) -> [Resolution] {
        let aspect = base.aspectRatio
        guard aspect > 0 else { return [] }
        return scaledFactors.compactMap { factor in
            var width = Int((Double(base.width) * factor / 8).rounded()) * 8
            var height = Int((Double(width) / aspect).rounded())
            if base.isPortrait {
                // Round on the long (vertical) side instead, so portrait
                // ladders mirror the landscape ones.
                height = Int((Double(base.height) * factor / 8).rounded()) * 8
                width = Int((Double(height) * aspect).rounded())
            }
            let size = Resolution(width: width, height: height)
            let pixels = size.scaled(by: scale)
            let limit = max(comfortablePixelDimension, max(base.width, base.height) * scale)
            guard pixels.width <= limit, pixels.height <= limit else { return nil }
            return size
        }
    }
}

public struct ConfigIssue: Hashable, Sendable, Identifiable {
    public enum Severity: Sendable { case error, warning }
    public enum Field: Sendable { case name, resolution, refreshRate, size, color, mirror, general }

    public var id: String { "\(field)-\(message)" }
    public let severity: Severity
    public let field: Field
    public let message: String
}

extension DisplayConfig {
    /// Problems that stop the display from connecting (errors) or that the
    /// user should know about (warnings).
    public var issues: [ConfigIssue] {
        var issues: [ConfigIssue] = []
        func error(_ field: ConfigIssue.Field, _ message: String) {
            issues.append(ConfigIssue(severity: .error, field: field, message: message))
        }
        func warning(_ field: ConfigIssue.Field, _ message: String) {
            issues.append(ConfigIssue(severity: .warning, field: field, message: message))
        }

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error(.name, "Give the display a name.")
        }
        let maxPoints = ModePlan.maxPixelDimension / scale
        for size in [resolution] + additionalResolutions {
            if size.width < ModePlan.minimumDimension || size.height < ModePlan.minimumDimension {
                error(.resolution, "\(size) is too small. Both sides need at least \(ModePlan.minimumDimension) points.")
            } else if size.width > maxPoints || size.height > maxPoints {
                error(.resolution, "\(size)\(hiDPI ? " HiDPI" : "") is too large. Each side can be at most \(maxPoints) points\(hiDPI ? " with HiDPI on" : "").")
            }
        }
        let plan = ModePlan(config: self)
        if plan.maxPixels.width > ModePlan.comfortablePixelDimension
            || plan.maxPixels.height > ModePlan.comfortablePixelDimension
        {
            if plan.maxPixels.width <= ModePlan.maxPixelDimension, plan.maxPixels.height <= ModePlan.maxPixelDimension {
                warning(.resolution, "Renders up to \(plan.maxPixels) pixels, which uses a lot of graphics memory.")
            }
        }
        for rate in allRefreshRates where rate < 1 || rate > 360 {
            error(.refreshRate, "\(Presets.refreshLabel(rate)) is outside 1–360 Hz.")
        }
        if diagonalInches < 1 || diagonalInches > 300 {
            error(.size, "The diagonal must be between 1 and 300 inches.")
        }
        if colorGamut == .custom, !customPrimaries.isPlausible {
            error(.color, "The custom primaries don't form a valid gamut around the white point.")
        }
        if mirror.kind != .off, mirror.targetUUID == nil {
            warning(.mirror, "Choose which display to mirror with.")
        }
        if mirror.kind == .mirrorsTarget, becomesMainDisplay {
            error(.mirror, "A display that shows another display's picture can't be the main display. Turn off one of the two.")
        }
        return issues
    }

    public var hasErrors: Bool { issues.contains { $0.severity == .error } }
}

/// How much work it takes to bring a connected display in line with an
/// edited config.
public enum ApplyKind: Int, Comparable, Sendable {
    /// Nothing the running display cares about changed.
    case none
    /// Placement, mirroring or main-display choice only.
    case arrangement
    /// The offered modes changed; they can be swapped on the live display.
    case modes
    /// Name, size, color, identity or a larger framebuffer: the display has
    /// to be recreated.
    case reconnect

    public static func < (lhs: ApplyKind, rhs: ApplyKind) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension DisplayConfig {
    /// `framebuffer` is the running display's real maximum pixel size, when
    /// it differs from what `applied` would plan (after Make Default, say).
    public func applyKind(comparedTo applied: DisplayConfig, framebuffer: Resolution? = nil) -> ApplyKind {
        let plan = ModePlan(config: self), appliedPlan = ModePlan(config: applied)
        let limit = framebuffer ?? appliedPlan.maxPixels
        // The reported millimetres come from the diagonal and the shape, and
        // are fixed when the display is created.
        let size = PhysicalSize.millimeters(diagonalInches: diagonalInches, resolution: resolution)
        let appliedSize = PhysicalSize.millimeters(diagonalInches: applied.diagonalInches, resolution: applied.resolution)
        if name != applied.name || identity != applied.identity
            || abs(size.width - appliedSize.width) > 0.5 || abs(size.height - appliedSize.height) > 0.5
            || effectivePrimaries != applied.effectivePrimaries
            || abs(diagonalInches - applied.diagonalInches) > 0.001
            || plan.maxPixels.width > limit.width
            || plan.maxPixels.height > limit.height
        {
            return .reconnect
        }
        if plan.modes != appliedPlan.modes || plan.hiDPI != appliedPlan.hiDPI {
            return .modes
        }
        if placement != applied.placement || mirror.kind != applied.mirror.kind
            || mirror.targetUUID != applied.mirror.targetUUID || becomesMainDisplay != applied.becomesMainDisplay
        {
            return .arrangement
        }
        return .none
    }
}
