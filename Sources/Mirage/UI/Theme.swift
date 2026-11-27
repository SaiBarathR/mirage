import AppKit
import SwiftUI

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

extension NSColor {
    /// Solid amber, the app's only accent.
    static let mirageAccent = NSColor(name: "MirageAccent") { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 1.0, green: 0.745, blue: 0.212, alpha: 1)   // #FFBE36
            : NSColor(srgbRed: 0.918, green: 0.620, blue: 0.035, alpha: 1)  // #EA9E09
    }

    /// Amber dark enough to read as text on the window background.
    static let mirageAccentText = NSColor(name: "MirageAccentText") { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 1.0, green: 0.812, blue: 0.420, alpha: 1)   // #FFCF6B
            : NSColor(srgbRed: 0.541, green: 0.325, blue: 0.0, alpha: 1)   // #8A5300
    }

    static let mirageAccentWash = NSColor(name: "MirageAccentWash") { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 1.0, green: 0.745, blue: 0.212, alpha: 0.14)
            : NSColor(srgbRed: 0.918, green: 0.620, blue: 0.035, alpha: 0.14)
    }

    static let mirageConnected = NSColor(name: "MirageConnected") { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.33, green: 0.80, blue: 0.45, alpha: 1)
            : NSColor(srgbRed: 0.13, green: 0.60, blue: 0.27, alpha: 1)
    }
}

extension Color {
    static let mirageAccent = Color(nsColor: .mirageAccent)
    static let mirageAccentText = Color(nsColor: .mirageAccentText)
    static let mirageAccentWash = Color(nsColor: .mirageAccentWash)
    static let mirageConnected = Color(nsColor: .mirageConnected)
}
