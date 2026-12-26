import Foundation
import Testing
@testable import AMDLCore

private actor MockAMDLClient: AMDLClientProtocol {
    var authState: AuthSnapshot = AuthSnapshot(state: "needs_login")
    var savedPreferences: DownloadPreferences = .default
    var jobs: [Job] = []
    var lastJobItemsLimit: Int?
    var resolveCalledCount: Int = 0
    var stateError: Error?

    func setStateError(_ error: Error?) {
        stateError = error
    }

    func setAuthState(_ next: AuthSnapshot) {
        authState = next
    }

    func getState() async throws -> NativeStateResponse {
        if let stateError { throw stateError }
        return NativeStateResponse(
            runtime: RuntimeState(phase: "ready", sessionVerified: authState.isAuthenticated),
            session: authState,
            downloadDirectory: "/tmp/downloads"
        )
    }
    func setDownloadDirectory(_ path: String) async throws -> DownloadDirectoryResponse {
        DownloadDirectoryResponse(downloadDirectory: path)
    }
    func getProcessing(scope: String?) async throws -> ProcessingResponse { ProcessingResponse() }
    func login(email: String, password: String) async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_2fa")
        return authState
    }
    func submitTwoFactor(code: String) async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "authenticated", region: "us")
        return authState
    }
    func getInteraction() async throws -> AuthInteraction? { nil }
    func answerInteraction(_ answer: InteractionAnswer) async throws {}
    func cancelLogin() async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_login")
        return authState
    }
    func recheck() async throws -> AuthSnapshot { authState }
    func retryRuntime() async throws -> AuthSnapshot { authState }
    func signOut() async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_login")
        return authState
    }
    func getJobLocation(id: String) async throws -> JobLocation { JobLocation(path: "/tmp/downloads/\(id)") }
    func startPlayback(songId: String, region: String) async throws -> PlaybackStartResponse {
        PlaybackStartResponse(ok: false)
    }
    func stopPlayback() async throws {}
    func fetchPlaybackData(path: String) async throws -> Data { Data() }
    func fetchLyrics(region: String, songId: String) async throws -> LyricsResponse? { nil }
    func fetchMotionCover(region: String, kind: String, id: String) async throws -> Data? { nil }
    func getCatalogSession() async throws -> CatalogSession { CatalogSession(authenticated: true, storefront: "us") }
    func getCatalogHome(region: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [BrowseGroup(type: "albums", title: "Home-\(region)")])
    }
    func getCatalogDiscover(region: String) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [BrowseGroup(type: "playlists", title: "Discover-\(region)")])
    }
    func getCatalogLibrary(region: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [])
    }
    func getCatalogLibraryDetail(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, resource: BrowseResource(id: id, type: "library-playlists", title: "Lib \(id)"))
    }
    func getCatalogSearch(region: String, term: String, type: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [BrowseGroup(type: type, title: "Search:\(term)")])
    }
    func getCatalogDetail(region: String, type: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, resource: BrowseResource(id: id, type: type, title: "Detail \(id)"))
    }
    func getCatalogArtistAlbums(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [])
    }
    func getCatalogRecommendation(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [])
    }
    func resolveBrowserDownload(url: String) async throws -> ResolveDownloadResponse {
        resolveCalledCount += 1
        return ResolveDownloadResponse(url: url)
    }
    func getCapabilities() async throws -> CapabilitiesResponse {
        CapabilitiesResponse(qualities: [QualityCapability(id: "alac", label: "ALAC", available: true)])
    }
    func getDownloadSettings() async throws -> DownloadPreferencesResponse {
        DownloadPreferencesResponse(preferences: savedPreferences, defaults: .default)
    }
    func saveDownloadSettings(_ preferences: DownloadPreferences) async throws -> DownloadPreferencesResponse {
        savedPreferences = preferences
        return DownloadPreferencesResponse(preferences: preferences, defaults: .default, overridden: true)
    }
    func resetDownloadSettings() async throws -> DownloadPreferencesResponse {
        savedPreferences = .default
        return DownloadPreferencesResponse(preferences: .default, defaults: .default, overridden: false)
    }
    func getDownloadConcurrency() async throws -> DownloadConcurrencyResponse {
        DownloadConcurrencyResponse(concurrency: 2, defaultConcurrency: 2, min: 1, max: 8)
    }
    func saveDownloadConcurrency(_ concurrency: Int) async throws -> DownloadConcurrencyResponse {
        DownloadConcurrencyResponse(concurrency: concurrency, defaultConcurrency: 2, min: 1, max: 8, overridden: true)
    }
    func listJobs(limit: Int, summary: Bool) async throws -> JobsListResponse {
        JobsListResponse(jobs: jobs)
    }
    func createJobs(_ request: CreateJobsRequest) async throws -> CreateJobsResponse {
        let created = request.urls.enumerated().map { idx, url in
            Job(id: "job-\(idx + 1)", url: url, quality: request.quality, existingPolicy: request.existingPolicy, status: "queued")
        }
        jobs.insert(contentsOf: created, at: 0)
        return CreateJobsResponse(jobs: created)
    }
    func getJob(id: String) async throws -> Job {
        jobs.first { $0.id == id } ?? Job(id: id, url: "")
    }
    func getJobItems(id: String, offset: Int, limit: Int) async throws -> JobItemsResponse {
        lastJobItemsLimit = limit
        return JobItemsResponse(items: [])
    }
    func cancelJob(id: String) async throws {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = "cancelled"
        }
    }
    func retryJob(id: String) async throws {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = "queued"
        }
    }
    func deleteJob(id: String, deleteFiles: Bool) async throws {
        jobs.removeAll { $0.id == id }
    }
}

@MainActor
@Suite("StoreStateMachineTests")
struct StoreStateMachineTests {
    @Test func authStorePhoneFormattingAndLoginFlow() async {
        #expect(AuthStore.formatAccountInput("138 0013 8000") == "+8613800138000")
        #expect(AuthStore.formatAccountInput("+1 415 555 0100") == "+14155550100")
        #expect(AuthStore.formatAccountInput("00447700900123") == "+447700900123")
        #expect(AuthStore.formatAccountInput("user@icloud.com") == "user@icloud.com")
        #expect(AuthStore.formatAccountInput("8613800138000", dialCode: "+86") == "+8613800138000")

        let mock = MockAMDLClient()
        let auth = AuthStore(client: mock)
        var signedOutFired = false
        auth.onSignedOut = { signedOutFired = true }
        await auth.login(account: "13800138000", password: "secret")
        #expect(auth.snapshot.needsTwoFactor)

        await auth.submitCode("123456")
        #expect(auth.snapshot.isAuthenticated)
        #expect(auth.snapshot.region == "us")

        await auth.signOut()
        #expect(auth.snapshot.needsLogin)
        #expect(signedOutFired)
    }

    @Test func catalogStoreNavigationRegionAndSearch() async {
        let mock = MockAMDLClient()
        let catalog = CatalogStore(client: mock)

        await catalog.loadDiscover()
        #expect(catalog.discoverData?.groups.first?.title == "Discover-us")

        await catalog.setRegion("jp")
        #expect(catalog.region == "jp")
        #expect(catalog.discoverData?.groups.first?.title == "Discover-jp")

        await catalog.pushRoute(.detail(type: "albums", id: "100", title: "Album A"))
        #expect(catalog.activeDetail?.resource?.id == "100")
        #expect(catalog.canGoBack)

        await catalog.goBack()
        #expect(catalog.currentRoute == nil)
        #expect(catalog.canGoForward)

        await catalog.goForward()
        #expect(catalog.activeDetail?.resource?.id == "100")

        catalog.searchTerm = "Beethoven"
        await catalog.performSearch()
        #expect(catalog.searchResults?.groups.first?.title == "Search:Beethoven")
    }

    @Test func catalogStoreAdoptsSessionRegionAndProtectsManualSelection() async {
        let mock = MockAMDLClient()
        let catalog = CatalogStore(client: mock)

        #expect(!catalog.hasUserSelectedRegion)
        await catalog.adoptSessionRegion("jp")
        #expect(catalog.region == "jp")
        #expect(!catalog.hasUserSelectedRegion)

        await catalog.setRegion("cn")
        #expect(catalog.region == "cn")
        #expect(catalog.hasUserSelectedRegion)

        await catalog.adoptSessionRegion("gb")
        #expect(catalog.region == "cn")

        catalog.homeData = BrowseResponse(storefront: "cn", groups: [])
        catalog.libraryPlaylists = BrowseResponse(storefront: "cn", groups: [])
        catalog.clearAuthenticatedData()
        #expect(catalog.homeData == nil)
        #expect(catalog.libraryPlaylists == nil)
        #expect(!catalog.hasUserSelectedRegion)
    }

    @Test func downloadsStoreFixesLimitLibraryPlaylistPersistenceAndBackoff() async {
        let suiteName = "com.amdl.tests.downloads.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mock = MockAMDLClient()
        let toast = ToastStore()
        let store = DownloadsStore(client: mock, toast: toast, defaults: defaults)

        store.selectedQuality = "atmos"
        store.existingPolicy = "overwrite"
        let reloaded = DownloadsStore(client: mock, toast: toast, defaults: defaults)
        #expect(reloaded.selectedQuality == "atmos")
        #expect(reloaded.existingPolicy == "overwrite")

        let libPlaylistURL = "https://music.apple.com/library/playlist/p.abc123"
        let enqueued = await store.resolveAndEnqueue(url: libPlaylistURL)
        #expect(enqueued)
        #expect(await mock.resolveCalledCount == 0)
        #expect(store.jobs.first?.url == libPlaylistURL)

        await store.loadJobItems(jobId: store.jobs[0].id)
        let usedLimit = await mock.lastJobItemsLimit
        #expect(usedLimit == 100)

        // Active job -> 1s
        #expect(store.pollingInterval() == .seconds(1))

        // Idle foreground -> 5s, idle background -> 15s
        store.jobs = []
        store.isAppActive = true
        #expect(store.pollingInterval() == .seconds(5))
        store.isAppActive = false
        #expect(store.pollingInterval() == .seconds(15))
    }

    @Test func appStoreToleratesTransientPollTimeoutsAfterReady() async {
        let mock = MockAMDLClient()
        let appStore = AppStore()
        appStore.configureMockClient(mock)

        await mock.setAuthState(AuthSnapshot(state: "authenticated", region: "tw"))
        await appStore.syncState()
        #expect(appStore.runtimeState.isReady)
        #expect(appStore.serviceError == nil)
        #expect(appStore.catalog.region == "tw")

        await mock.setStateError(URLError(.timedOut))
        await appStore.syncState()
        #expect(appStore.consecutivePollFailures == 1)
        #expect(appStore.serviceError == nil)

        await appStore.syncState()
        #expect(appStore.consecutivePollFailures == 2)
        #expect(appStore.serviceError == nil)

        await appStore.syncState()
        #expect(appStore.consecutivePollFailures == 3)
        #expect(appStore.serviceError != nil)

        await mock.setStateError(nil)
        await appStore.syncState()
        #expect(appStore.consecutivePollFailures == 0)
        #expect(appStore.serviceError == nil)
    }

    @Test func downloadsStoreEnqueueCancelRetryAndSettings() async {
        let mock = MockAMDLClient()
        let toast = ToastStore()
        let store = DownloadsStore(client: mock, toast: toast)

        let ok = await store.enqueue(urls: ["https://music.apple.com/us/album/a/1"])
        #expect(ok)
        #expect(store.jobs.count == 1)
        let jobId = store.jobs[0].id

        await store.cancel(jobId: jobId)
        #expect(store.jobs.first?.status == "cancelled")

        await store.retry(jobId: jobId)
        #expect(store.jobs.first?.status == "queued")

        store.preferences.coverSize = "2000x2000"
        await store.saveSettings()
        let reloaded = try? await mock.getDownloadSettings()
        #expect(reloaded?.preferences.coverSize == "2000x2000")

        await store.resetSettings()
        #expect(store.preferences.coverSize == DownloadPreferences.default.coverSize)

        await store.delete(jobId: jobId)
        #expect(store.jobs.isEmpty)
    }

    @Test func audioPlayerEngineLyricIndexingAndQueue() {
        let lyrics = LyricsResponse(lines: [
            LyricLine(
                start: 1000,
                end: 3000,
                text: "Hello world",
                words: [
                    LyricWord(start: 1000, end: 1800, text: "Hello "),
                    LyricWord(start: 1800, end: 3000, text: "world")
                ]
            ),
            LyricLine(start: 4000, end: 6000, text: "Second line")
        ])

        let p0 = AudioPlayerEngine.activeLyricPosition(in: lyrics, atSeconds: 0.5)
        #expect(p0.lineIndex == nil)

        let p1 = AudioPlayerEngine.activeLyricPosition(in: lyrics, atSeconds: 1.2)
        #expect(p1.lineIndex == 0)
        #expect(p1.wordIndex == 0)

        let p2 = AudioPlayerEngine.activeLyricPosition(in: lyrics, atSeconds: 2.1)
        #expect(p2.lineIndex == 0)
        #expect(p2.wordIndex == 1)

        let p3 = AudioPlayerEngine.activeLyricPosition(in: lyrics, atSeconds: 4.5)
        #expect(p3.lineIndex == 1)
        #expect(p3.wordIndex == nil)

        let engine = AudioPlayerEngine()
        let t1 = BrowseResource(id: "1", type: "songs", title: "One")
        let t2 = BrowseResource(id: "2", type: "songs", title: "Two")
        engine.queue = [t1, t2]
        engine.currentIndex = 0
        engine.currentTrack = t1
        engine.nextTrack()
        #expect(engine.currentTrack?.id == "2")
        engine.previousTrack()
        #expect(engine.currentTrack?.id == "1")
    }

    @Test func repeatModeShuffleAndQueueOperations() {
        let suiteName = "com.amdl.tests.player.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(RepeatMode.off.next == .all)
        #expect(RepeatMode.all.next == .one)
        #expect(RepeatMode.one.next == .off)

        let engine = AudioPlayerEngine(defaults: defaults)
        #expect(!engine.isShuffleEnabled)
        #expect(engine.repeatMode == .off)

        engine.toggleShuffle()
        engine.cycleRepeatMode()
        #expect(engine.isShuffleEnabled)
        #expect(engine.repeatMode == .all)

        let reloaded = AudioPlayerEngine(defaults: defaults)
        #expect(reloaded.isShuffleEnabled)
        #expect(reloaded.repeatMode == .all)

        reloaded.toggleShuffle()
        reloaded.cycleRepeatMode()
        #expect(!reloaded.isShuffleEnabled)
        #expect(reloaded.repeatMode == .one)

        let t1 = BrowseResource(id: "1", type: "songs", title: "One")
        let t2 = BrowseResource(id: "2", type: "songs", title: "Two")
        let t3 = BrowseResource(id: "3", type: "songs", title: "Three")
        let t4 = BrowseResource(id: "4", type: "songs", title: "Four")

        // Empty queue playNext & appendToQueue
        let emptyA = AudioPlayerEngine(defaults: defaults)
        emptyA.playNext(t1, region: "us", client: nil)
        #expect(emptyA.queue.map(\.id) == ["1"])
        #expect(emptyA.currentTrack?.id == "1")

        let emptyB = AudioPlayerEngine(defaults: defaults)
        emptyB.appendToQueue(t2, region: "us", client: nil)
        #expect(emptyB.queue.map(\.id) == ["2"])
        #expect(emptyB.currentTrack?.id == "2")

        // Non-empty queue deduplication on playNext
        emptyA.queue = [t1, t2, t3]
        emptyA.currentIndex = 0
        emptyA.currentTrack = t1
        emptyA.playNext(t3, region: "us", client: nil)
        #expect(emptyA.queue.map(\.id) == ["1", "3", "2"])
        #expect(emptyA.currentIndex == 0)

        emptyA.appendToQueue(t4, region: "us", client: nil)
        #expect(emptyA.queue.map(\.id) == ["1", "3", "2", "4"])

        // Wrap-around on repeatMode == .all
        let wrapEngine = AudioPlayerEngine(defaults: defaults)
        wrapEngine.repeatMode = .all
        wrapEngine.isShuffleEnabled = false
        wrapEngine.queue = [t1, t2]
        wrapEngine.currentIndex = 1
        wrapEngine.currentTrack = t2
        wrapEngine.nextTrack()
        #expect(wrapEngine.currentTrack?.id == "1")
        wrapEngine.currentTime = 0
        wrapEngine.previousTrack()
        #expect(wrapEngine.currentTrack?.id == "2")
    }

    @Test func catalogRecentSearchesDeduplicationCapAndClear() async {
        let suiteName = "com.amdl.tests.catalog.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mock = MockAMDLClient()
        let catalog = CatalogStore(client: mock, defaults: defaults)

        for i in 1...10 {
            catalog.searchTerm = "Query \(i)"
            await catalog.performSearch()
        }
        #expect(catalog.recentSearches.count == 8)
        #expect(catalog.recentSearches.first == "Query 10")
        #expect(catalog.recentSearches.last == "Query 3")

        // Deduplicate & move to front
        catalog.recordSearch("Query 5")
        #expect(catalog.recentSearches.count == 8)
        #expect(catalog.recentSearches.first == "Query 5")

        // Persisted across reload
        let reloaded = CatalogStore(client: mock, defaults: defaults)
        #expect(reloaded.recentSearches == catalog.recentSearches)

        reloaded.removeRecentSearch("Query 5")
        #expect(!reloaded.recentSearches.contains("Query 5"))

        reloaded.clearRecentSearches()
        #expect(reloaded.recentSearches.isEmpty)
    }

    @Test func downloadsStoreResolveAndEnqueueBatchMixedURLs() async {
        let mock = MockAMDLClient()
        let toast = ToastStore()
        let store = DownloadsStore(client: mock, toast: toast)

        let raw = """
        https://music.apple.com/us/album/alpha/111
        https://music.apple.com/library/playlist/p.xyz789
        https://music.apple.com/us/album/alpha/111

          https://music.apple.com/us/song/beta/222
        """
        await store.resolveAndEnqueueBatch(rawInput: raw)
        #expect(store.jobs.count == 3)
        // /library/playlist/ skipped resolveBrowserDownload -> called twice for the two catalog URLs
        #expect(await mock.resolveCalledCount == 2)
        let jobURLs = Set(store.jobs.map(\.url))
        #expect(jobURLs.contains("https://music.apple.com/us/album/alpha/111"))
        #expect(jobURLs.contains("https://music.apple.com/library/playlist/p.xyz789"))
        #expect(jobURLs.contains("https://music.apple.com/us/song/beta/222"))
        #expect(toast.message?.contains("3") == true)
    }
}
