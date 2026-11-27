import Foundation

/// Reads the virtual screens defined in BetterDisplay's preferences so they can
/// be recreated in Mirage. Only the shape of each screen is carried over
/// (name, sizes, refresh rates, HiDPI); each imported display gets its own
/// identity so both apps can run side by side during the switch.
public enum BetterDisplayImport {
    public static let defaultsDomain = "pro.betterdisplay.BetterDisplay"

    public static func configs(fromPreferences prefs: [String: Any]) -> [DisplayConfig] {
        let tags = intList(prefs["virtualScreenTagIDs"])
        return tags.compactMap { tag in config(tag: tag, prefs: prefs) }
    }

    static func config(tag: Int, prefs: [String: Any]) -> DisplayConfig? {
        func value(_ key: String) -> Any? { prefs["\(key)@VirtualScreen:\(tag)"] }

        // [[width, height, flags], ...]
        let sizes = nestedIntList(value("resolutionList"))
            .filter { $0.count >= 2 && $0[0] > 0 && $0[1] > 0 }
            .map { Resolution(width: $0[0], height: $0[1]) }
        let aspectWidth = int(value("aspectWidth")) ?? 16
        let aspectHeight = int(value("aspectHeight")) ?? 9

        var base: Resolution
        if let first = sizes.first {
            base = first
        } else if aspectWidth > 0, aspectHeight > 0 {
            base = Resolution(width: 1920, height: 1920 * aspectHeight / aspectWidth / 2 * 2)
        } else {
            return nil
        }
        if bool(value("wasLastConnectAspectFlipped")) == true { base = base.swapped }

        let rates = intList(value("refreshRates")).map(Double.init).filter { $0 > 0 }
        let displayTag = int(value("displayTagID"))
        let name = (displayTag.flatMap { prefs["name@Display:\($0)"] as? String })
            ?? "Virtual \(aspectWidth):\(aspectHeight)"
        let hiDPI = displayTag.flatMap { bool(prefs["hasHiDPI@Display:\($0)"]) } ?? true

        return DisplayConfig(
            name: name,
            resolution: base,
            hiDPI: hiDPI,
            refreshRate: rates.max() ?? 60,
            additionalRefreshRates: Array(rates.sorted(by: >).dropFirst()),
            additionalResolutions: Array(sizes.dropFirst()).map { $0.isPortrait == base.isPortrait ? $0 : $0.swapped },
            includeScaledModes: true,
            connectAtLaunch: bool(value("connected")) ?? true
        )
    }

    // BetterDisplay stores lists as JSON-looking strings ("[3]", "[[1920,1080,0]]").

    static func intList(_ raw: Any?) -> [Int] {
        if let numbers = raw as? [NSNumber] { return numbers.map(\.intValue) }
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [NSNumber]
        else { return [] }
        return parsed.map(\.intValue)
    }

    static func nestedIntList(_ raw: Any?) -> [[Int]] {
        if let lists = raw as? [[NSNumber]] { return lists.map { $0.map(\.intValue) } }
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [[NSNumber]]
        else { return [] }
        return parsed.map { $0.map(\.intValue) }
    }

    static func int(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber { return number.intValue }
        if let text = raw as? String { return Int(text) }
        return nil
    }

    static func bool(_ raw: Any?) -> Bool? {
        if let number = raw as? NSNumber { return number.boolValue }
        if let text = raw as? String { return ["1", "true", "yes"].contains(text.lowercased()) }
        return nil
    }
}
