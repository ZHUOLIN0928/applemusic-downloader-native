import Foundation

public struct ReleaseUpdateInfo: Sendable, Equatable {
    public var currentVersion: String
    public var latestVersion: String
    public var releaseURL: URL
    public var notes: String?
    public var isUpdateAvailable: Bool

    public init(
        currentVersion: String,
        latestVersion: String,
        releaseURL: URL,
        notes: String? = nil,
        isUpdateAvailable: Bool
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.releaseURL = releaseURL
        self.notes = notes
        self.isUpdateAvailable = isUpdateAvailable
    }
}

public actor ReleaseUpdateChecker {
    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    private let repository: String
    private let session: URLSession
    private var lastCheckedAt: Date?
    private var cachedResult: ReleaseUpdateInfo?
    private let minimumInterval: TimeInterval

    public init(
        repository: String = "Andrew05213/applemusic-downloader-native",
        session: URLSession = .shared,
        minimumInterval: TimeInterval = 3600
    ) {
        self.repository = repository
        self.session = session
        self.minimumInterval = minimumInterval
    }

    public func check(currentVersion: String, force: Bool = false) async throws -> ReleaseUpdateInfo? {
        if !force, let lastCheckedAt, Date().timeIntervalSince(lastCheckedAt) < minimumInterval {
            return cachedResult
        }

        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AMDLNative", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard release.draft != true, release.prerelease != true,
              let releaseURL = URL(string: release.html_url) else {
            return nil
        }

        let latest = Self.normalizeVersion(release.tag_name)
        let current = Self.normalizeVersion(currentVersion)
        let available = Self.isVersion(latest, newerThan: current)

        let info = ReleaseUpdateInfo(
            currentVersion: current,
            latestVersion: latest,
            releaseURL: releaseURL,
            notes: release.body,
            isUpdateAvailable: available
        )
        self.lastCheckedAt = Date()
        self.cachedResult = info
        return info
    }

    public static func normalizeVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    public static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: "-").first?.split(separator: ".").compactMap { Int($0) } ?? []
        let b = rhs.split(separator: "-").first?.split(separator: ".").compactMap { Int($0) } ?? []
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
