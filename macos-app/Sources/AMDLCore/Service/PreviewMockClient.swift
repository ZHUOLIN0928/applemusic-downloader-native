import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Opt-in interactive preview client used ONLY when launched with `--ui-preview`.
/// Allows experiencing every SwiftUI screen, Liquid Glass control, syllable-synced
/// lyrics, queue, downloads, and Settings before an ARM64 Linux guest image is bundled.
public actor PreviewMockClient: AMDLClientProtocol {
    private var downloadDir: String
    private var preferences: DownloadPreferences = .default
    private var concurrency: Int = 3
    private var jobs: [Job]
    private var authState: AuthSnapshot
    private let previewAudioURL: URL?
    private let coverURLs: [String]
    private var pollTick: Int = 0

    public init() {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        self.downloadDir = music.appendingPathComponent("Apple Music Downloads").path
        self.authState = AuthSnapshot(state: "authenticated", region: "cn")
        self.previewAudioURL = Self.generateWarmPreviewAudio()
        self.coverURLs = Self.generateEditorialCovers()
        self.jobs = [
            Job(
                id: "preview-job-active-01",
                url: "https://music.apple.com/cn/album/summer-solstice/100001",
                title: "夏至 · 无损母带合集",
                transfer: JobTransfer(
                    bytes: 48_200_000,
                    bytesPerSecond: 14_800_000,
                    phase: "downloading",
                    totals: JobTransferTotals(bytes: 48_200_000, totalBytes: 86_000_000, items: 6, progress: 0.42)
                ),
                quality: "alac",
                existingPolicy: "skip",
                status: "running",
                total: 6,
                succeeded: 2,
                items: [
                    JobItem(id: "i1", jobId: "preview-job-active-01", sourceId: "1001", name: "01. 夏至未至", status: "succeeded"),
                    JobItem(id: "i2", jobId: "preview-job-active-01", sourceId: "1002", name: "02. 海风与白昼", status: "succeeded"),
                    JobItem(id: "i3", jobId: "preview-job-active-01", sourceId: "1003", name: "03. 暮色钢琴曲", status: "running"),
                    JobItem(id: "i4", jobId: "preview-job-active-01", sourceId: "1004", name: "04. 玻璃海", status: "queued"),
                    JobItem(id: "i5", jobId: "preview-job-active-01", sourceId: "1005", name: "05. 晚风回响", status: "queued"),
                    JobItem(id: "i6", jobId: "preview-job-active-01", sourceId: "1006", name: "06. 星夜序章", status: "queued")
                ]
            ),
            Job(
                id: "preview-job-done-02",
                url: "https://music.apple.com/cn/album/midnight-sessions/100002",
                title: "Midnight Piano Sessions (Hi-Res Lossless)",
                transfer: JobTransfer(
                    bytes: 124_600_000,
                    bytesPerSecond: 0,
                    phase: "finalizing",
                    totals: JobTransferTotals(bytes: 124_600_000, totalBytes: 124_600_000, items: 4, progress: 1.0)
                ),
                quality: "flac",
                existingPolicy: "skip",
                status: "succeeded",
                total: 4,
                succeeded: 4,
                items: [
                    JobItem(id: "d1", jobId: "preview-job-done-02", sourceId: "2001", name: "01. Nocturne in Glass", status: "succeeded"),
                    JobItem(id: "d2", jobId: "preview-job-done-02", sourceId: "2002", name: "02. Quiet Rain", status: "succeeded"),
                    JobItem(id: "d3", jobId: "preview-job-done-02", sourceId: "2003", name: "03. Soft Horizon", status: "succeeded"),
                    JobItem(id: "d4", jobId: "preview-job-done-02", sourceId: "2004", name: "04. First Light", status: "succeeded")
                ]
            )
        ]
    }

    private func cover(at index: Int) -> String {
        guard !coverURLs.isEmpty else { return "" }
        return coverURLs[index % coverURLs.count]
    }

    private func audioURLString() -> String? {
        previewAudioURL?.absoluteString
    }

    private func sampleTracks() -> [BrowseResource] {
        let preview = audioURLString()
        return [
            BrowseResource(id: "1001", type: "songs", title: "夏至未至", artist: "林屿", albumTitle: "夏至", releaseDate: "2026-06-21", genres: ["华语流行"], audioVariants: ["lossless", "hi-res-lossless"], artistId: "9001", artwork: cover(at: 0), previewUrl: preview, url: "https://music.apple.com/cn/song/1001", downloadable: true, duration: 24_000, discNumber: 1, trackNumber: 1),
            BrowseResource(id: "1002", type: "songs", title: "海风与白昼", artist: "林屿", albumTitle: "夏至", releaseDate: "2026-06-21", genres: ["华语流行"], audioVariants: ["lossless"], artistId: "9001", artwork: cover(at: 2), previewUrl: preview, url: "https://music.apple.com/cn/song/1002", downloadable: true, duration: 24_000, discNumber: 1, trackNumber: 2),
            BrowseResource(id: "1003", type: "songs", title: "暮色钢琴曲", artist: "陈默", albumTitle: "Midnight Piano Sessions", releaseDate: "2026-04-12", genres: ["古典", "器乐"], audioVariants: ["hi-res-lossless", "dolby-atmos"], artistId: "9002", artwork: cover(at: 1), previewUrl: preview, url: "https://music.apple.com/cn/song/1003", downloadable: true, duration: 24_000, discNumber: 1, trackNumber: 3),
            BrowseResource(id: "1004", type: "songs", title: "玻璃海 (Acoustic)", artist: "苏晴", albumTitle: "清澈集", releaseDate: "2026-09-08", genres: ["独立民谣"], audioVariants: ["lossless"], artistId: "9003", artwork: cover(at: 3), previewUrl: preview, url: "https://music.apple.com/cn/song/1004", downloadable: true, duration: 24_000, discNumber: 1, trackNumber: 4),
            BrowseResource(id: "1005", type: "songs", title: "Nocturne in Glass", artist: "Claire Laurent", albumTitle: "Midnight Piano Sessions", releaseDate: "2026-04-12", genres: ["器乐"], audioVariants: ["hi-res-lossless"], artistId: "9004", artwork: cover(at: 4), previewUrl: preview, url: "https://music.apple.com/cn/song/1005", downloadable: true, duration: 24_000, discNumber: 1, trackNumber: 5)
        ]
    }

    private func sampleAlbums() -> [BrowseResource] {
        [
            BrowseResource(id: "100001", type: "albums", title: "夏至", artist: "林屿", editorialLabel: "Apple Music 编辑精选", releaseDate: "2026-06-21", genres: ["华语流行"], audioVariants: ["hi-res-lossless"], artistId: "9001", artwork: cover(at: 0), url: "https://music.apple.com/cn/album/100001", downloadable: true, trackCount: 5),
            BrowseResource(id: "100002", type: "albums", title: "Midnight Piano Sessions", artist: "陈默 & Claire Laurent", editorialLabel: "杜比全景声 · 高解析无损", releaseDate: "2026-04-12", genres: ["器乐"], audioVariants: ["hi-res-lossless", "dolby-atmos"], artistId: "9002", artwork: cover(at: 1), url: "https://music.apple.com/cn/album/100002", downloadable: true, trackCount: 5),
            BrowseResource(id: "100003", type: "albums", title: "清澈集", artist: "苏晴", releaseDate: "2026-09-08", genres: ["独立民谣"], audioVariants: ["lossless"], artistId: "9003", artwork: cover(at: 2), url: "https://music.apple.com/cn/album/100003", downloadable: true, trackCount: 5),
            BrowseResource(id: "100004", type: "albums", title: "City After Rain", artist: "Haruka Sato", releaseDate: "2026-11-01", genres: ["爵士"], audioVariants: ["lossless"], artistId: "9005", artwork: cover(at: 3), url: "https://music.apple.com/cn/album/100004", downloadable: true, trackCount: 5),
            BrowseResource(id: "100005", type: "albums", title: "极简声景 Vol. 2", artist: "Studio North", releaseDate: "2026-10-18", genres: ["氛围音乐"], audioVariants: ["hi-res-lossless"], artistId: "9006", artwork: cover(at: 4), url: "https://music.apple.com/cn/album/100005", downloadable: true, trackCount: 5),
            BrowseResource(id: "100006", type: "albums", title: "Silver Horizon", artist: "KAI", releaseDate: "2026-12-03", genres: ["电子"], audioVariants: ["hi-res-lossless"], artistId: "9007", artwork: cover(at: 5), url: "https://music.apple.com/cn/album/100006", downloadable: true, trackCount: 5)
        ]
    }

    private func samplePlaylists() -> [BrowseResource] {
        [
            BrowseResource(id: "pl.preview-favorites", type: "library-playlists", title: "我喜欢的无损单曲", artist: "个人资料库", artwork: cover(at: 3), url: "https://music.apple.com/cn/playlist/pl.preview-favorites", downloadable: true, trackCount: 5),
            BrowseResource(id: "pl.preview-coding", type: "library-playlists", title: "深夜专注 · 器乐精选", artist: "个人资料库", artwork: cover(at: 1), url: "https://music.apple.com/cn/playlist/pl.preview-coding", downloadable: true, trackCount: 5),
            BrowseResource(id: "pl.preview-vocal", type: "library-playlists", title: "清透人声试音集", artist: "个人资料库", artwork: cover(at: 5), url: "https://music.apple.com/cn/playlist/pl.preview-vocal", downloadable: true, trackCount: 5)
        ]
    }

    public func getState() async throws -> NativeStateResponse {
        NativeStateResponse(
            runtime: RuntimeState(
                runtime: "native-lite",
                phase: "ready",
                stage: "preview",
                guestMachine: "aarch64",
                regions: ["cn", "us", "hk", "tw", "jp", "kr", "gb"],
                sessionVerified: true,
                authState: authState.state,
                accelerator: "hvf"
            ),
            session: authState,
            downloadDirectory: downloadDir,
            native: true
        )
    }

    public func setDownloadDirectory(_ path: String) async throws -> DownloadDirectoryResponse {
        downloadDir = path
        return DownloadDirectoryResponse(downloadDirectory: path)
    }

    public func getProcessing(scope: String?) async throws -> ProcessingResponse {
        ProcessingResponse(jobs: [])
    }

    public func login(email: String, password: String) async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_2fa", region: "cn")
        return authState
    }

    public func submitTwoFactor(code: String) async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "authenticated", region: "cn")
        return authState
    }

    public func getInteraction() async throws -> AuthInteraction? { nil }
    public func answerInteraction(_ answer: InteractionAnswer) async throws {}
    public func cancelLogin() async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_login")
        return authState
    }
    public func recheck() async throws -> AuthSnapshot { authState }
    public func retryRuntime() async throws -> AuthSnapshot { authState }
    public func signOut() async throws -> AuthSnapshot {
        authState = AuthSnapshot(state: "needs_login")
        return authState
    }
    public func getJobLocation(id: String) async throws -> JobLocation {
        JobLocation(directory: downloadDir)
    }

    public func startPlayback(songId: String, region: String) async throws -> PlaybackStartResponse {
        throw ServiceAPIError(code: "preview_mode_audio", message: "界面预览模式使用本地试听音轨")
    }

    public func stopPlayback() async throws {}
    public func fetchPlaybackData(path: String) async throws -> Data { Data() }

    public func fetchLyrics(region: String, songId: String) async throws -> LyricsResponse? {
        LyricsResponse(lines: [
            LyricLine(start: 400, end: 4200, text: "夏风轻轻掠过玻璃窗台", words: [
                LyricWord(start: 400, end: 1100, text: "夏风"),
                LyricWord(start: 1100, end: 1900, text: "轻轻"),
                LyricWord(start: 1900, end: 2700, text: "掠过"),
                LyricWord(start: 2700, end: 4200, text: "玻璃窗台")
            ]),
            LyricLine(start: 4400, end: 8600, text: "光影落在琴键上慢慢晕开", words: [
                LyricWord(start: 4400, end: 5300, text: "光影"),
                LyricWord(start: 5300, end: 6400, text: "落在琴键上"),
                LyricWord(start: 6400, end: 7400, text: "慢慢"),
                LyricWord(start: 7400, end: 8600, text: "晕开")
            ]),
            LyricLine(start: 8800, end: 13200, text: "每一个音节都清澈如海", words: [
                LyricWord(start: 8800, end: 10000, text: "每一个"),
                LyricWord(start: 10000, end: 11200, text: "音节都"),
                LyricWord(start: 11200, end: 13200, text: "清澈如海")
            ]),
            LyricLine(start: 13500, end: 18000, text: "在原生声场里安静停驻", words: [
                LyricWord(start: 13500, end: 15200, text: "在原生声场里"),
                LyricWord(start: 15200, end: 18000, text: "安静停驻")
            ]),
            LyricLine(start: 18400, end: 23500, text: "此刻只听见最纯粹的回响", words: [
                LyricWord(start: 18400, end: 19800, text: "此刻只听见"),
                LyricWord(start: 19800, end: 21500, text: "最纯粹的"),
                LyricWord(start: 21500, end: 23500, text: "回响")
            ])
        ])
    }

    public func fetchMotionCover(region: String, kind: String, id: String) async throws -> Data? { nil }

    public func getCatalogSession() async throws -> CatalogSession {
        CatalogSession(authenticated: true, storefront: "cn", region: "cn", regions: ["cn", "us", "hk", "tw", "jp", "kr", "gb"])
    }

    public func getCatalogHome(region: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [
            BrowseGroup(type: "albums", items: sampleAlbums(), title: "为你精选 · 无损专辑"),
            BrowseGroup(type: "songs", items: sampleTracks(), title: "近期热播单曲")
        ], feed: "home")
    }

    public func getCatalogDiscover(region: String) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [
            BrowseGroup(type: "albums", items: sampleAlbums(), title: "新发现 · 编辑推荐"),
            BrowseGroup(type: "songs", items: sampleTracks(), title: "热门曲目"),
            BrowseGroup(type: "playlists", items: samplePlaylists(), title: "精选歌单")
        ], feed: "discover")
    }

    public func getCatalogLibrary(region: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [
            BrowseGroup(type: "library-playlists", items: samplePlaylists(), title: "我的歌单")
        ], feed: "library")
    }

    public func getCatalogLibraryDetail(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        let playlist = samplePlaylists().first(where: { $0.id == id }) ?? samplePlaylists()[0]
        return BrowseResponse(storefront: region, resource: playlist, tracks: sampleTracks())
    }

    public func getCatalogSearch(region: String, term: String, type: String, offset: Int) async throws -> BrowseResponse {
        let q = term.lowercased()
        let tracks = sampleTracks().filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) }
        let albums = sampleAlbums().filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) }
        return BrowseResponse(
            storefront: region,
            groups: [
                BrowseGroup(type: "songs", items: tracks.isEmpty ? sampleTracks() : tracks, title: "歌曲"),
                BrowseGroup(type: "albums", items: albums.isEmpty ? sampleAlbums() : albums, title: "专辑")
            ],
            bestResults: Array((albums.isEmpty ? sampleAlbums() : albums).prefix(2))
        )
    }

    public func getCatalogDetail(region: String, type: String, id: String, offset: Int) async throws -> BrowseResponse {
        let album = sampleAlbums().first(where: { $0.id == id }) ?? sampleAlbums()[0]
        return BrowseResponse(storefront: region, resource: album, tracks: sampleTracks())
    }

    public func getCatalogArtistAlbums(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [BrowseGroup(type: "albums", items: sampleAlbums(), title: "全部专辑")])
    }

    public func getCatalogRecommendation(region: String, id: String, offset: Int) async throws -> BrowseResponse {
        BrowseResponse(storefront: region, groups: [BrowseGroup(type: "albums", items: sampleAlbums(), title: "相关推荐")])
    }

    public func resolveBrowserDownload(url: String) async throws -> ResolveDownloadResponse {
        ResolveDownloadResponse(url: url, sourceStorefront: "cn", targetStorefront: "cn", converted: false)
    }

    public func getCapabilities() async throws -> CapabilitiesResponse {
        CapabilitiesResponse(
            queue: QueueCapability(state: "ready"),
            qualities: [
                QualityCapability(id: "alac", label: "ALAC", available: true),
                QualityCapability(id: "flac", label: "FLAC", available: true),
                QualityCapability(id: "mp3", label: "MP3", available: true),
                QualityCapability(id: "aac-lc", label: "AAC-LC", available: true)
            ],
            wrapper: WrapperStatus(status: "online", loginCompleted: true),
            jobExecutorConfigured: true
        )
    }

    public func getDownloadSettings() async throws -> DownloadPreferencesResponse {
        DownloadPreferencesResponse(preferences: preferences, defaults: .default, overridden: false)
    }

    public func saveDownloadSettings(_ preferences: DownloadPreferences) async throws -> DownloadPreferencesResponse {
        self.preferences = preferences
        return DownloadPreferencesResponse(preferences: preferences, defaults: .default, overridden: true)
    }

    public func resetDownloadSettings() async throws -> DownloadPreferencesResponse {
        self.preferences = .default
        return DownloadPreferencesResponse(preferences: .default, defaults: .default, overridden: false)
    }

    public func getDownloadConcurrency() async throws -> DownloadConcurrencyResponse {
        DownloadConcurrencyResponse(concurrency: concurrency, defaultConcurrency: 3, min: 1, max: 8, overridden: concurrency != 3)
    }

    public func saveDownloadConcurrency(_ concurrency: Int) async throws -> DownloadConcurrencyResponse {
        self.concurrency = max(1, min(8, concurrency))
        return DownloadConcurrencyResponse(concurrency: self.concurrency, defaultConcurrency: 3, min: 1, max: 8, overridden: self.concurrency != 3)
    }

    public func listJobs(limit: Int, summary: Bool) async throws -> JobsListResponse {
        advanceActiveJobs()
        return JobsListResponse(jobs: jobs)
    }

    private func advanceActiveJobs() {
        pollTick += 1
        let speedSamples: [Int64] = [12_400_000, 14_800_000, 16_300_000, 19_800_000, 15_200_000, 17_600_000]
        for idx in jobs.indices where jobs[idx].isActive {
            let totalBytes = jobs[idx].transfer?.totals?.totalBytes ?? 86_000_000
            let currentProgress = jobs[idx].transfer?.totals?.progress ?? 0.0
            let nextProgress = min(1.0, currentProgress + 0.07)
            let speed = nextProgress >= 1.0 ? 0 : speedSamples[(pollTick + idx) % speedSamples.count]
            let nextBytes = Int64(Double(totalBytes) * nextProgress)
            let itemCount = max(1, jobs[idx].total)
            let doneCount = nextProgress >= 1.0 ? itemCount : min(itemCount - 1, Int(floor(nextProgress * Double(itemCount))))

            let phase: String
            if nextProgress >= 0.96 { phase = "finalizing" }
            else if nextProgress >= 0.85 { phase = "tagging" }
            else { phase = "downloading" }

            var updatedItems = jobs[idx].items ?? []
            for itemIdx in updatedItems.indices {
                if itemIdx < doneCount || nextProgress >= 1.0 {
                    updatedItems[itemIdx].status = "succeeded"
                } else if itemIdx == doneCount {
                    updatedItems[itemIdx].status = "running"
                } else {
                    updatedItems[itemIdx].status = "queued"
                }
            }

            jobs[idx].items = updatedItems
            jobs[idx].succeeded = doneCount
            jobs[idx].status = nextProgress >= 1.0 ? "succeeded" : "running"
            jobs[idx].transfer = JobTransfer(
                bytes: nextBytes,
                bytesPerSecond: speed,
                phase: phase,
                totals: JobTransferTotals(
                    bytes: nextBytes,
                    totalBytes: totalBytes,
                    items: itemCount,
                    progress: nextProgress
                )
            )
        }
    }

    public func createJobs(_ request: CreateJobsRequest) async throws -> CreateJobsResponse {
        let created = request.urls.enumerated().map { idx, url in
            let title = (request.titles != nil && idx < request.titles!.count) ? request.titles![idx] : url
            let newJobId = "preview-\(UUID().uuidString.prefix(8))"
            return Job(
                id: newJobId,
                url: url,
                title: title,
                transfer: JobTransfer(
                    bytes: 0,
                    bytesPerSecond: 13_200_000,
                    phase: "downloading",
                    totals: JobTransferTotals(bytes: 0, totalBytes: 38_000_000, items: 1, progress: 0.04)
                ),
                quality: request.quality,
                existingPolicy: request.existingPolicy,
                status: "running",
                total: 1,
                succeeded: 0,
                items: [JobItem(id: UUID().uuidString, jobId: newJobId, sourceId: "999", name: title, status: "running")]
            )
        }
        jobs.insert(contentsOf: created, at: 0)
        return CreateJobsResponse(jobs: created)
    }

    public func getJob(id: String) async throws -> Job {
        jobs.first(where: { $0.id == id }) ?? Job(id: id, url: "")
    }

    public func getJobItems(id: String, offset: Int, limit: Int) async throws -> JobItemsResponse {
        let items = jobs.first(where: { $0.id == id })?.items ?? []
        return JobItemsResponse(items: items, total: items.count)
    }

    public func cancelJob(id: String) async throws {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = "cancelled"
        }
    }

    public func retryJob(id: String) async throws {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = "running"
            let totalBytes = jobs[idx].transfer?.totals?.totalBytes ?? 38_000_000
            jobs[idx].succeeded = 0
            jobs[idx].transfer = JobTransfer(
                bytes: 0,
                bytesPerSecond: 14_100_000,
                phase: "downloading",
                totals: JobTransferTotals(bytes: 0, totalBytes: totalBytes, items: max(1, jobs[idx].total), progress: 0.05)
            )
        }
    }

    public func deleteJob(id: String, deleteFiles: Bool) async throws {
        jobs.removeAll(where: { $0.id == id })
    }

    /// Generates 6 vibrant editorial 600×600 PNG covers cached in temporaryDirectory.
    private static func generateEditorialCovers() -> [String] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("amdl-preview-covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let palettes: [([CGFloat], [CGFloat], [CGFloat])] = [
            ([0.98, 0.42, 0.32], [0.96, 0.68, 0.24], [0.46, 0.16, 0.32]), // Solstice Coral-Amber dusk
            ([0.10, 0.18, 0.48], [0.22, 0.36, 0.84], [0.06, 0.09, 0.22]), // Midnight Cobalt-Indigo glass
            ([0.14, 0.56, 0.54], [0.36, 0.80, 0.72], [0.08, 0.24, 0.30]), // Misty Jade-Teal horizon
            ([0.62, 0.08, 0.20], [0.92, 0.22, 0.34], [0.20, 0.03, 0.09]), // Crimson Velvet studio
            ([0.92, 0.66, 0.20], [0.98, 0.84, 0.42], [0.34, 0.20, 0.12]), // Golden Hour vinyl
            ([0.38, 0.44, 0.54], [0.76, 0.82, 0.90], [0.16, 0.20, 0.28])  // Minimalist Silver-Slate waves
        ]

        let size = 600
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var urls: [String] = []

        for (index, palette) in palettes.enumerated() {
            let fileURL = dir.appendingPathComponent("cover-\(index + 1).png")
            if FileManager.default.fileExists(atPath: fileURL.path) {
                urls.append(fileURL.absoluteString)
                continue
            }
            guard let ctx = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }

            let (c1, c2, c3) = palette
            let gradColors = [
                CGColor(colorSpace: colorSpace, components: [c1[0], c1[1], c1[2], 1.0])!,
                CGColor(colorSpace: colorSpace, components: [c2[0], c2[1], c2[2], 1.0])!,
                CGColor(colorSpace: colorSpace, components: [c3[0], c3[1], c3[2], 1.0])!
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 0.52, 1.0]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }

            // Soft luminous glass orb highlights for Apple Music editorial depth
            let orbColors = [
                CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.34])!,
                CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.0])!
            ] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: orbColors, locations: [0.0, 1.0]) {
                let cx = CGFloat(180 + (index * 65) % 260)
                let cy = CGFloat(340 - (index * 35) % 140)
                ctx.drawRadialGradient(radial, startCenter: CGPoint(x: cx, y: cy), startRadius: 10, endCenter: CGPoint(x: cx, y: cy), endRadius: 270, options: [])
            }

            // Subtle concentric vinyl/wave rings
            ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.14])!)
            ctx.setLineWidth(1.5)
            for ring in 0..<4 {
                let radius = CGFloat(110 + ring * 58)
                let rect = CGRect(x: 300 - radius, y: 300 - radius, width: radius * 2, height: radius * 2)
                ctx.strokeEllipse(in: rect)
            }

            if let image = ctx.makeImage(),
               let dest = CGImageDestinationCreateWithURL(fileURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                if CGImageDestinationFinalize(dest) {
                    urls.append(fileURL.absoluteString)
                }
            }
        }
        return urls
    }

    /// Generates a 24-second gentle warm major-7th electric-piano style WAV preview in /tmp.
    private static func generateWarmPreviewAudio() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("amdl-ui-preview-chord.wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }

        let sampleRate = 44_100
        let duration = 24
        let numSamples = sampleRate * duration
        let chords: [[Double]] = [
            [261.63, 329.63, 392.00, 493.88],
            [220.00, 261.63, 329.63, 392.00],
            [174.61, 220.00, 261.63, 392.00],
            [196.00, 246.94, 293.66, 392.00]
        ]

        var pcm = Data(capacity: numSamples * 2)
        for i in 0..<numSamples {
            let t = Double(i) / Double(sampleRate)
            let bar = Int(t / 4.0) % chords.count
            let localT = t.truncatingRemainder(dividingBy: 4.0)
            let env = min(1.0, localT / 0.08) * exp(-localT * 0.42)
            let fadeOut = t > 22.5 ? max(0.0, (24.0 - t) / 1.5) : 1.0
            var sample = 0.0
            for f in chords[bar] {
                sample += sin(2.0 * .pi * f * t) * 0.14
                sample += sin(2.0 * .pi * f * 2.0 * t) * 0.03
            }
            let clamped = max(-1.0, min(1.0, sample * env * fadeOut))
            var int16 = Int16(clamped * 28_000.0).littleEndian
            withUnsafeBytes(of: &int16) { pcm.append(contentsOf: $0) }
        }

        var header = Data()
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { header.append(contentsOf: $0) }
        }
        let dataSize = UInt32(pcm.count)
        header.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36 + dataSize))
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(1))
        appendLE(UInt32(sampleRate))
        appendLE(UInt32(sampleRate * 2))
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        header.append(contentsOf: "data".utf8)
        appendLE(dataSize)
        header.append(pcm)
        try? header.write(to: url)
        return url
    }
}
