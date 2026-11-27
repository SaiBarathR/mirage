import Foundation

/// A dotted release version ("v0.1.0", "1.2"), compared numerically.
public struct ReleaseVersion: Comparable, Sendable {
    public let components: [Int]

    public init?(_ rawValue: String) {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.first?.lowercased() == "v" { value.removeFirst() }
        let pieces = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(pieces.count),
              pieces.allSatisfy({ !$0.isEmpty && $0.count <= 9 && $0.allSatisfy(\.isASCIIDigit) })
        else { return nil }
        components = pieces.compactMap { Int($0) }
    }

    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        for index in 0..<max(lhs.components.count, rhs.components.count) {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    public static func == (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

/// The parts of a GitHub release the update checker reads.
public struct GitHubRelease: Decodable, Equatable, Sendable {
    public let tagName: String
    public let htmlURL: URL

    public init(tagName: String, htmlURL: URL) {
        self.tagName = tagName
        self.htmlURL = htmlURL
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }

    public static let repositoryPath = "/SaiBarathR/mirage"
    public static let releasesPage = URL(string: "https://github.com\(repositoryPath)/releases")!
    public static let latestEndpoint = URL(string: "https://api.github.com/repos\(repositoryPath)/releases/latest")!

    /// Only this repository's release pages are ever opened.
    public var trustedURL: URL? {
        guard htmlURL.scheme?.lowercased() == "https", htmlURL.host?.lowercased() == "github.com",
              htmlURL.path.hasPrefix(Self.repositoryPath + "/releases/")
        else { return nil }
        return htmlURL
    }
}
