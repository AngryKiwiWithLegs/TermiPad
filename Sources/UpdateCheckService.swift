import Foundation

/// Notification-style "new version available" hint (track-protoid user commitment: option A).
///
/// **Read-only network + parsing**: calls `https://api.github.com/repos/AngryKiwiWithLegs/TermiPad/releases/latest`
/// to fetch the latest release tag and page. Settings shows the result, and "Open on GitHub" opens the release page —
/// it **never** downloads automatically, **never** unpacks, and **never** replaces the .app under ~/Applications.
///
/// Why no automatic download: the project's own red lines (`docs/product-roadmap.md:8` "will not evolve into a public remote shell"
/// + `docs/private-beta-release-audit.md:7` "external distribution not cleared for now"). Automatic download is
/// the switch that triggers gate G6 (Developer ID + Hardened Runtime + notarization); it would bypass the Mac's
/// Gatekeeper trust chain + introduce a supply-chain attack surface. Manual download keeps the user **always** on the Apple-
/// controlled dmg verification path.
///
/// The update_check_code block of the verify-macos.sh static guard forbids launching child processes / auto-opening apps / writing
/// its own .app files to ~/Applications and so on. The text above avoids the `Process` symbol + left parenthesis string keyword so that
/// the mcp_code guard's grep for the same name does not match it (grep is context-free).
enum UpdateCheckService {
    /// User preference key: defaults to false — same pattern as autoEnrich / discoveryPreview;
    /// the user must turn it on explicitly before any network request is made. TermiPad promises that "automatic/network" features are all off by default.
    static let enabledDefaultsKey = "TermiPad.updateCheckEnabled"

    /// The TermiPad version the user currently has installed (read from CFBundleShortVersionString).
    /// `check()` compares the latest release tag_name with this value to decide .upToDate / .updateAvailable.
    static func currentAppVersion() -> String {
        UpdateCheckService.currentAppVersionFromBundle()
    }

    private static func currentAppVersionFromBundle(bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    /// Only metadata shown to the user; results are not stored.
    enum CheckResult: Equatable {
        case upToDate(latest: String)
        case updateAvailable(latest: String, releasePage: URL)
        /// The repository has not published a release yet.
        case noRelease
        case checkFailed
        case disabled
    }

    /// GitHub releases API endpoint. A fixed constant, not read from UserDefaults —
    /// an attacker cannot change the endpoint to redirect it to a malicious server.
    static let apiEndpoint = URL(string: "https://api.github.com/repos/AngryKiwiWithLegs/TermiPad/releases/latest")!

    /// Public API: the "Check for Updates…" menu item calls this.
    /// The success/failure result is returned directly to the caller (in-memory only), and the UI shows it in an alert.
    static func check(
        session: URLSession = .shared,
        currentVersion: String = UpdateCheckService.currentAppVersion()
    ) async -> CheckResult {
        guard UserDefaults.standard.bool(forKey: enabledDefaultsKey) else {
            return .disabled
        }
        do {
            let (data, response) = try await session.data(from: apiEndpoint)
            switch (response as? HTTPURLResponse)?.statusCode {
            case .some(200...299): break
            case .some(404): return .noRelease
            default: return .checkFailed
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let version = displayVersion(release.tag_name)
            guard isNewer(latest: version, current: currentVersion) else { return .upToDate(latest: version) }
            // The reply is network data: open nothing but a GitHub page from it.
            guard let page = URL(string: release.html_url), page.scheme == "https", page.host == "github.com" else {
                return .checkFailed
            }
            return .updateAvailable(latest: version, releasePage: page)
        } catch {
            return .checkFailed
        }
    }

    private static func displayVersion(_ tag: String) -> String {
        tag.lowercased().hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    /// Compares major.minor.patch; missing parts count as 0 and a pre-release suffix ("-beta") is ignored.
    /// A tag that is not a version counts as newer, so the user can look for themselves.
    static func isNewer(latest: String, current: String) -> Bool {
        func numbers(_ version: String) -> [Int]? {
            let core = displayVersion(version).prefix { $0 != "-" && $0 != "+" }
            let parts = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            guard !parts.contains(nil) else { return nil }
            return (0..<3).map { $0 < parts.count ? parts[$0]! : 0 }
        }
        guard let latest = numbers(latest), let current = numbers(current) else { return true }
        return current.lexicographicallyPrecedes(latest)
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
    }
}
