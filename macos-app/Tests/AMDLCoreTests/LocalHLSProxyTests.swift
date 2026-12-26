import Foundation
import Testing
@testable import AMDLCore

private actor MockPlaybackClient: AMDLClientProtocol {
    let initData = Data("FAKE_INIT_MP4_BYTES_0123456789".utf8)
    let seg0Data = Data("FAKE_SEGMENT_0_BYTES_ABCDEFGHIJ".utf8)
    var initFetchCount = 0
    var segmentFetchCounts: [Int: Int] = [:]

    func fetchPlaybackData(path: String) async throws -> Data {
        if path.hasSuffix("/init") {
            initFetchCount += 1
            return initData
        }
        if let segRange = path.range(of: "/segment/"),
           let idx = Int(path[segRange.upperBound...]) {
            segmentFetchCounts[idx, default: 0] += 1
            if idx == 0 { return seg0Data }
            return Data("SEG_\(idx)_BYTES".utf8)
        }
        throw ServiceAPIError(code: "not_found", message: "missing")
    }

    func getState() async throws -> NativeStateResponse { fatalError() }
    func setDownloadDirectory(_ path: String) async throws -> DownloadDirectoryResponse { fatalError() }
    func getProcessing(scope: String?) async throws -> ProcessingResponse { fatalError() }
    func login(email: String, password: String) async throws -> AuthSnapshot { fatalError() }
    func submitTwoFactor(code: String) async throws -> AuthSnapshot { fatalError() }
    func getInteraction() async throws -> AuthInteraction? { fatalError() }
    func answerInteraction(_ answer: InteractionAnswer) async throws { fatalError() }
    func cancelLogin() async throws -> AuthSnapshot { fatalError() }
    func recheck() async throws -> AuthSnapshot { fatalError() }
    func retryRuntime() async throws -> AuthSnapshot { fatalError() }
    func signOut() async throws -> AuthSnapshot { fatalError() }
    func getJobLocation(id: String) async throws -> JobLocation { fatalError() }
    func startPlayback(songId: String, region: String) async throws -> PlaybackStartResponse { fatalError() }
    func stopPlayback() async throws {}
    func fetchLyrics(region: String, songId: String) async throws -> LyricsResponse? { nil }
    func fetchMotionCover(region: String, kind: String, id: String) async throws -> Data? { nil }
    func getCatalogSession() async throws -> CatalogSession { fatalError() }
    func getCatalogHome(region: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogDiscover(region: String) async throws -> BrowseResponse { fatalError() }
    func getCatalogLibrary(region: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogLibraryDetail(region: String, id: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogSearch(region: String, term: String, type: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogDetail(region: String, type: String, id: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogArtistAlbums(region: String, id: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func getCatalogRecommendation(region: String, id: String, offset: Int) async throws -> BrowseResponse { fatalError() }
    func resolveBrowserDownload(url: String) async throws -> ResolveDownloadResponse { fatalError() }
    func getCapabilities() async throws -> CapabilitiesResponse { fatalError() }
    func getDownloadSettings() async throws -> DownloadPreferencesResponse { fatalError() }
    func saveDownloadSettings(_ preferences: DownloadPreferences) async throws -> DownloadPreferencesResponse { fatalError() }
    func resetDownloadSettings() async throws -> DownloadPreferencesResponse { fatalError() }
    func getDownloadConcurrency() async throws -> DownloadConcurrencyResponse { fatalError() }
    func saveDownloadConcurrency(_ concurrency: Int) async throws -> DownloadConcurrencyResponse { fatalError() }
    func listJobs(limit: Int, summary: Bool) async throws -> JobsListResponse { fatalError() }
    func createJobs(_ request: CreateJobsRequest) async throws -> CreateJobsResponse { fatalError() }
    func getJob(id: String) async throws -> Job { fatalError() }
    func getJobItems(id: String, offset: Int, limit: Int) async throws -> JobItemsResponse { fatalError() }
    func cancelJob(id: String) async throws {}
    func retryJob(id: String) async throws {}
    func deleteJob(id: String, deleteFiles: Bool) async throws {}
}

@Suite("LocalHLSProxyTests")
struct LocalHLSProxyTests {
    @Test func playlistInitSegmentRangeAndWrongSecret() async throws {
        let proxy = LocalHLSProxy()
        let mock = MockPlaybackClient()
        let stream = StreamInfo(
            mime: "audio/mp4; codecs=\"mp4a.40.2\"",
            duration: 6.5,
            timestampOffset: 0,
            segments: [
                StreamSegment(start: 0, duration: 3.2),
                StreamSegment(start: 3.2, duration: 3.3)
            ]
        )

        let playlistURL = try await proxy.register(
            stream: stream,
            streamPath: "/api/native/playback/0123456789abcdef0123456789abcdef",
            client: mock
        )
        defer { Task { await proxy.stop() } }

        // 1. Playlist
        let (playlistData, playlistResp) = try await URLSession.shared.data(from: playlistURL)
        let httpPlaylist = try #require(playlistResp as? HTTPURLResponse)
        #expect(httpPlaylist.statusCode == 200)
        #expect(httpPlaylist.value(forHTTPHeaderField: "Content-Type") == "application/vnd.apple.mpegurl")
        let playlistText = String(decoding: playlistData, as: UTF8.self)
        #expect(playlistText.contains("#EXT-X-VERSION:7"))
        #expect(playlistText.contains("#EXT-X-MAP:URI=\"init.mp4\""))
        #expect(playlistText.contains("seg/0.m4s"))
        #expect(playlistText.contains("seg/1.m4s"))
        #expect(playlistText.contains("#EXT-X-ENDLIST"))

        // 2. Init segment
        let initURL = playlistURL.deletingLastPathComponent().appendingPathComponent("init.mp4")
        let (initData, initResp) = try await URLSession.shared.data(from: initURL)
        let httpInit = try #require(initResp as? HTTPURLResponse)
        #expect(httpInit.statusCode == 200)
        #expect(httpInit.value(forHTTPHeaderField: "Content-Type") == "audio/mp4")
        #expect(initData == Data("FAKE_INIT_MP4_BYTES_0123456789".utf8))

        // 3. Segment 0 with byte Range request
        let segURL = playlistURL.deletingLastPathComponent().appendingPathComponent("seg/0.m4s")
        var rangeReq = URLRequest(url: segURL)
        rangeReq.setValue("bytes=0-9", forHTTPHeaderField: "Range")
        let (rangeData, rangeResp) = try await URLSession.shared.data(for: rangeReq)
        let httpRange = try #require(rangeResp as? HTTPURLResponse)
        #expect(httpRange.statusCode == 206)
        #expect(rangeData == Data("FAKE_SEGME".utf8))

        // 4. Wrong secret -> 404
        let badURL = URL(string: "http://127.0.0.1:\(playlistURL.port!)/wrongsecret/playlist.m3u8")!
        let (_, badResp) = try await URLSession.shared.data(from: badURL)
        #expect((badResp as? HTTPURLResponse)?.statusCode == 404)
    }

    @Test func cachingLRUAndRestartAfterStop() async throws {
        let proxy = LocalHLSProxy()
        let mock = MockPlaybackClient()
        let segments = (0..<8).map { StreamSegment(start: Double($0), duration: 1.0) }
        let stream = StreamInfo(
            mime: "audio/mp4; codecs=\"mp4a.40.2\"",
            duration: 8.0,
            timestampOffset: 0,
            segments: segments
        )

        let playlistURL = try await proxy.register(
            stream: stream,
            streamPath: "/api/native/playback/session1",
            client: mock
        )
        let base = playlistURL.deletingLastPathComponent()

        // Fetch init twice -> only 1 backend fetch due to cache
        _ = try await URLSession.shared.data(from: base.appendingPathComponent("init.mp4"))
        _ = try await URLSession.shared.data(from: base.appendingPathComponent("init.mp4"))
        #expect(await mock.initFetchCount == 1)

        // Fetch 8 segments -> LRU cache retains at most 6
        for i in 0..<8 {
            _ = try await URLSession.shared.data(from: base.appendingPathComponent("seg/\(i).m4s"))
        }
        #expect(await proxy.cachedSegmentCount == 6)

        // Segment 7 is cached (no extra fetch)
        _ = try await URLSession.shared.data(from: base.appendingPathComponent("seg/7.m4s"))
        #expect(await mock.segmentFetchCounts[7] == 1)

        // Stop clears cache and listener; register restarts cleanly
        await proxy.stop()
        #expect(await proxy.cachedSegmentCount == 0)
        #expect(!(await proxy.isListening))

        let restartedURL = try await proxy.register(
            stream: stream,
            streamPath: "/api/native/playback/session2",
            client: mock
        )
        defer { Task { await proxy.stop() } }
        let (_, restartResp) = try await URLSession.shared.data(from: restartedURL)
        #expect((restartResp as? HTTPURLResponse)?.statusCode == 200)
    }
}
