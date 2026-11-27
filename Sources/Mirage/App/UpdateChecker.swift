import AppKit
import Foundation
import MirageCore

/// Checks GitHub Releases for a newer Mirage, at most once a day (or when
/// asked). It only tells; installing stays a manual step, and only this
/// repository's release pages are ever opened.
@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case current
        case available(GitHubRelease)
        case failed
    }

    @Published private(set) var state: State = .idle
    @Published var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: Keys.automatic) }
    }

    private let defaults: UserDefaults
    private let currentVersion: ReleaseVersion
    private let interval: TimeInterval = 24 * 60 * 60
    private var timer: Timer?

    private enum Keys {
        static let automatic = "checksForUpdatesAutomatically"
        static let lastCheck = "lastUpdateCheck"
        static let tag = "latestReleaseTag"
        static let url = "latestReleaseURL"
        static let dismissed = "dismissedReleaseTag"
    }

    init(defaults: UserDefaults = .standard,
         currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0")
    {
        self.defaults = defaults
        self.currentVersion = ReleaseVersion(currentVersion) ?? ReleaseVersion("0.0.0")!
        checksAutomatically = defaults.object(forKey: Keys.automatic) as? Bool ?? true
        if let cached = cachedRelease(), isNewer(cached) { state = .available(cached) }
    }

    /// Starts the daily check. Mirage runs for weeks at a time, so it looks
    /// again every few hours rather than only at launch.
    func start() {
        Task { await checkIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.checkIfDue() }
            }
        }
    }

    var currentVersionText: String { currentVersion.components.map(String.init).joined(separator: ".") }

    /// A newer release the user hasn't dismissed.
    var availableRelease: GitHubRelease? {
        guard case .available(let release) = state,
              release.tagName != defaults.string(forKey: Keys.dismissed) else { return nil }
        return release
    }

    func checkIfDue() async {
        guard checksAutomatically else { return }
        if let last = defaults.object(forKey: Keys.lastCheck) as? Date, Date().timeIntervalSince(last) < interval { return }
        await check(manual: false)
    }

    func check(manual: Bool) async {
        guard state != .checking else { return }
        let previous = state
        state = .checking
        do {
            var request = URLRequest(url: GitHubRelease.latestEndpoint)
            request.timeoutInterval = 12
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard release.trustedURL != nil, ReleaseVersion(release.tagName) != nil else {
                throw URLError(.cannotParseResponse)
            }
            defaults.set(Date(), forKey: Keys.lastCheck)
            defaults.set(release.tagName, forKey: Keys.tag)
            defaults.set(release.htmlURL.absoluteString, forKey: Keys.url)
            state = isNewer(release) ? .available(release) : .current
        } catch {
            state = manual ? .failed : previous
        }
    }

    func dismiss() {
        guard let release = availableRelease else { return }
        defaults.set(release.tagName, forKey: Keys.dismissed)
        objectWillChange.send()
    }

    func openRelease() {
        NSWorkspace.shared.open(availableRelease?.trustedURL ?? GitHubRelease.releasesPage)
    }

    private func isNewer(_ release: GitHubRelease) -> Bool {
        guard let version = ReleaseVersion(release.tagName) else { return false }
        return version > currentVersion
    }

    private func cachedRelease() -> GitHubRelease? {
        guard let tag = defaults.string(forKey: Keys.tag), let raw = defaults.string(forKey: Keys.url),
              let url = URL(string: raw) else { return nil }
        let release = GitHubRelease(tagName: tag, htmlURL: url)
        return release.trustedURL == nil ? nil : release
    }
}
