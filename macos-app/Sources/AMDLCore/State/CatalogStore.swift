import Foundation
import Observation

public enum AppSection: String, CaseIterable, Sendable, Equatable {
    case home
    case discover
    case library
    case search
    case downloads
}

public enum NavigationRoute: Hashable, Sendable {
    case detail(type: String, id: String, title: String)
    case libraryDetail(id: String, title: String)
    case artistAlbums(id: String, title: String)
    case recommendation(id: String, title: String)

    public var title: String {
        switch self {
        case .detail(_, _, let title),
             .libraryDetail(_, let title),
             .artistAlbums(_, let title),
             .recommendation(_, let title):
            return title
        }
    }
}

@MainActor
@Observable
public final class CatalogStore {
    public static let supportedRegions: [String] = ["us", "cn", "hk", "tw", "jp", "kr", "gb"]

    public var selectedSection: AppSection = .discover
    public var region: String = "us"
    public private(set) var hasUserSelectedRegion: Bool = false
    public var navigationStack: [NavigationRoute] = []
    public var forwardStack: [NavigationRoute] = []

    public var homeData: BrowseResponse?
    public var discoverData: BrowseResponse?
    public var libraryPlaylists: BrowseResponse?
    public var searchTerm: String = ""
    public var searchScope: String = "songs"
    public var searchResults: BrowseResponse?
    public private(set) var recentSearches: [String] = []
    public var activeDetail: BrowseResponse?

    public var isLoading: Bool = false
    public var errorMessage: String?

    public var currentRoute: NavigationRoute? { navigationStack.last }
    public var canGoBack: Bool { !navigationStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    private static let recentSearchesKey = "amdl.catalog.recentSearches"
    private static let maxRecentSearches = 8
    private let defaults: UserDefaults
    private var client: (any AMDLClientProtocol)?
    private var activeTask: Task<Void, Never>?
    private var sectionTask: Task<Void, Never>?
    private var isLoadingSidebarLibrary: Bool = false

    public init(
        client: (any AMDLClientProtocol)? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.defaults = defaults
        self.recentSearches = defaults.stringArray(forKey: Self.recentSearchesKey) ?? []
    }

    public func recordSearch(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0 == trimmed }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > Self.maxRecentSearches {
            recentSearches = Array(recentSearches.prefix(Self.maxRecentSearches))
        }
        defaults.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    public func removeRecentSearch(_ term: String) {
        recentSearches.removeAll { $0 == term }
        defaults.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    public func clearRecentSearches() {
        recentSearches.removeAll()
        defaults.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    public func loadSidebarLibraryIfNeeded() async {
        guard let client, libraryPlaylists == nil, !isLoadingSidebarLibrary else { return }
        isLoadingSidebarLibrary = true
        defer { isLoadingSidebarLibrary = false }
        let targetRegion = region
        if let data = try? await client.getCatalogLibrary(region: targetRegion, offset: 0),
           self.region == targetRegion,
           self.libraryPlaylists == nil {
            self.libraryPlaylists = data
        }
    }

    public func bind(client: any AMDLClientProtocol) {
        self.client = client
    }

    public func selectSection(_ section: AppSection) {
        sectionTask?.cancel()
        selectedSection = section
        navigationStack.removeAll()
        forwardStack.removeAll()
        activeDetail = nil
        errorMessage = nil
        sectionTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            switch section {
            case .home:
                if self.homeData == nil { await self.loadHome() }
            case .discover:
                if self.discoverData == nil { await self.loadDiscover() }
            case .library:
                if self.libraryPlaylists == nil { await self.loadLibrary() }
            case .search, .downloads:
                break
            }
        }
    }

    public func setRegion(_ newRegion: String) async {
        hasUserSelectedRegion = true
        let normalized = newRegion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty, normalized != region.lowercased() else { return }
        await applyRegionAndReload(normalized)
    }

    public func adoptSessionRegion(_ newRegion: String) async {
        guard !hasUserSelectedRegion else { return }
        let normalized = newRegion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty, normalized != region.lowercased() else { return }
        await applyRegionAndReload(normalized)
    }

    public func clearAuthenticatedData() {
        libraryPlaylists = nil
        homeData = nil
        hasUserSelectedRegion = false
        if selectedSection == .library || selectedSection == .home {
            sectionTask?.cancel()
            activeTask?.cancel()
            isLoading = false
            errorMessage = nil
        }
    }

    private func applyRegionAndReload(_ normalized: String) async {
        region = normalized
        homeData = nil
        discoverData = nil
        libraryPlaylists = nil
        searchResults = nil
        if let route = currentRoute {
            await loadRoute(route)
        } else {
            switch selectedSection {
            case .home: await loadHome()
            case .discover: await loadDiscover()
            case .library: await loadLibrary()
            case .search:
                if !searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    await performSearch()
                }
            case .downloads: break
            }
        }
    }

    public func pushRoute(_ route: NavigationRoute) async {
        navigationStack.append(route)
        forwardStack.removeAll()
        await loadRoute(route)
    }

    public func goBack() async {
        guard let popped = navigationStack.popLast() else { return }
        forwardStack.append(popped)
        if let target = navigationStack.last {
            await loadRoute(target)
        } else {
            activeDetail = nil
            errorMessage = nil
        }
    }

    public func goForward() async {
        guard let next = forwardStack.popLast() else { return }
        navigationStack.append(next)
        await loadRoute(next)
    }

    public func refreshCurrent() async {
        if let route = currentRoute {
            await loadRoute(route)
            return
        }
        switch selectedSection {
        case .home:
            homeData = nil
            await loadHome()
        case .discover:
            discoverData = nil
            await loadDiscover()
        case .library:
            libraryPlaylists = nil
            await loadLibrary()
        case .search:
            await performSearch()
        case .downloads:
            break
        }
    }

    public func loadHome(offset: Int = 0) async {
        guard let client else { return }
        activeTask?.cancel()
        isLoading = true
        errorMessage = nil
        let targetRegion = region
        let task = Task { [weak self] in
            defer { if let self, !Task.isCancelled { self.isLoading = false } }
            do {
                let data = try await client.getCatalogHome(region: targetRegion, offset: offset)
                guard !Task.isCancelled, let self, self.region == targetRegion else { return }
                self.homeData = data
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = error.localizedDescription
            }
        }
        activeTask = task
        await task.value
    }

    public func loadDiscover() async {
        guard let client else { return }
        activeTask?.cancel()
        isLoading = true
        errorMessage = nil
        let targetRegion = region
        let task = Task { [weak self] in
            defer { if let self, !Task.isCancelled { self.isLoading = false } }
            do {
                let data = try await client.getCatalogDiscover(region: targetRegion)
                guard !Task.isCancelled, let self, self.region == targetRegion else { return }
                self.discoverData = data
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = error.localizedDescription
            }
        }
        activeTask = task
        await task.value
    }

    public func loadLibrary(offset: Int = 0) async {
        guard let client else { return }
        activeTask?.cancel()
        isLoading = true
        errorMessage = nil
        let targetRegion = region
        let task = Task { [weak self] in
            defer { if let self, !Task.isCancelled { self.isLoading = false } }
            do {
                let data = try await client.getCatalogLibrary(region: targetRegion, offset: offset)
                guard !Task.isCancelled, let self, self.region == targetRegion else { return }
                self.libraryPlaylists = data
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = error.localizedDescription
            }
        }
        activeTask = task
        await task.value
    }

    public func performSearch(offset: Int = 0) async {
        guard let client else { return }
        let trimmed = searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = nil
            return
        }
        recordSearch(trimmed)
        activeTask?.cancel()
        isLoading = true
        errorMessage = nil
        let targetRegion = region
        let scope = searchScope
        let task = Task { [weak self] in
            defer { if let self, !Task.isCancelled { self.isLoading = false } }
            do {
                let data = try await client.getCatalogSearch(region: targetRegion, term: trimmed, type: scope, offset: offset)
                guard !Task.isCancelled, let self else { return }
                self.searchResults = data
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = error.localizedDescription
            }
        }
        activeTask = task
        await task.value
    }

    private func loadRoute(_ route: NavigationRoute) async {
        guard let client else { return }
        activeTask?.cancel()
        isLoading = true
        errorMessage = nil
        let targetRegion = region
        let task = Task { [weak self] in
            defer { if let self, !Task.isCancelled { self.isLoading = false } }
            do {
                let data: BrowseResponse
                switch route {
                case .detail(let type, let id, _):
                    data = try await client.getCatalogDetail(region: targetRegion, type: type, id: id, offset: 0)
                case .libraryDetail(let id, _):
                    data = try await client.getCatalogLibraryDetail(region: targetRegion, id: id, offset: 0)
                case .artistAlbums(let id, _):
                    data = try await client.getCatalogArtistAlbums(region: targetRegion, id: id, offset: 0)
                case .recommendation(let id, _):
                    data = try await client.getCatalogRecommendation(region: targetRegion, id: id, offset: 0)
                }
                guard !Task.isCancelled, let self else { return }
                self.activeDetail = data
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = error.localizedDescription
            }
        }
        activeTask = task
        await task.value
    }
}
