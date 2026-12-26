import Foundation

public struct JobTransferItem: Codable, Sendable, Equatable, Identifiable {
    public var sourceId: String
    public var bytes: Int64
    public var totalBytes: Int64
    public var estimated: Bool?
    public var processedBytes: Int64
    public var progress: Double
    public var phase: String

    public var id: String { sourceId }

    public init(
        sourceId: String,
        bytes: Int64 = 0,
        totalBytes: Int64 = 0,
        estimated: Bool? = nil,
        processedBytes: Int64 = 0,
        progress: Double = 0,
        phase: String = "preparing"
    ) {
        self.sourceId = sourceId
        self.bytes = bytes
        self.totalBytes = totalBytes
        self.estimated = estimated
        self.processedBytes = processedBytes
        self.progress = progress
        self.phase = phase
    }
}

public struct JobTransferTotals: Codable, Sendable, Equatable {
    public var bytes: Int64
    public var totalBytes: Int64
    public var processedBytes: Int64
    public var items: Int
    public var unknownItems: Int
    public var estimated: Bool
    public var progress: Double

    public init(
        bytes: Int64 = 0,
        totalBytes: Int64 = 0,
        processedBytes: Int64 = 0,
        items: Int = 0,
        unknownItems: Int = 0,
        estimated: Bool = false,
        progress: Double = 0
    ) {
        self.bytes = bytes
        self.totalBytes = totalBytes
        self.processedBytes = processedBytes
        self.items = items
        self.unknownItems = unknownItems
        self.estimated = estimated
        self.progress = progress
    }
}

public struct JobTransfer: Codable, Sendable, Equatable {
    public var bytes: Int64
    public var bytesPerSecond: Int64
    public var at: Int64
    public var phase: String
    public var items: [JobTransferItem]?
    public var totals: JobTransferTotals?

    public init(
        bytes: Int64 = 0,
        bytesPerSecond: Int64 = 0,
        at: Int64 = 0,
        phase: String = "preparing",
        items: [JobTransferItem]? = nil,
        totals: JobTransferTotals? = nil
    ) {
        self.bytes = bytes
        self.bytesPerSecond = bytesPerSecond
        self.at = at
        self.phase = phase
        self.items = items
        self.totals = totals
    }
}

public struct JobItem: Codable, Sendable, Equatable, Identifiable {
    public var firstErrorCode: String?
    public var id: String
    public var jobId: String
    public var sourceId: String
    public var name: String?
    public var status: String
    public var attempt: Int
    public var errorCode: String?
    public var errorMessage: String?
    public var relativePath: String?
    public var createdAt: String?
    public var updatedAt: String?

    public init(
        firstErrorCode: String? = nil,
        id: String,
        jobId: String,
        sourceId: String,
        name: String? = nil,
        status: String,
        attempt: Int = 1,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        relativePath: String? = nil,
        createdAt: String? = nil,
        updatedAt: String? = nil
    ) {
        self.firstErrorCode = firstErrorCode
        self.id = id
        self.jobId = jobId
        self.sourceId = sourceId
        self.name = name
        self.status = status
        self.attempt = attempt
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.relativePath = relativePath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct JobFile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var jobId: String
    public var name: String
    public var size: Int64
    public var contentType: String?
    public var createdAt: String?
    public var unmanaged: Bool?

    public init(
        id: String,
        jobId: String,
        name: String,
        size: Int64,
        contentType: String? = nil,
        createdAt: String? = nil,
        unmanaged: Bool? = nil
    ) {
        self.id = id
        self.jobId = jobId
        self.name = name
        self.size = size
        self.contentType = contentType
        self.createdAt = createdAt
        self.unmanaged = unmanaged
    }
}

public struct Job: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var url: String
    public var title: String?
    public var transfer: JobTransfer?
    public var quality: String
    public var existingPolicy: String
    public var status: String
    public var attempt: Int
    public var total: Int
    public var succeeded: Int
    public var failed: Int
    public var skipped: Int
    public var unavailable: Int
    public var errorCode: String?
    public var errorMessage: String?
    public var createdAt: String?
    public var updatedAt: String?
    public var startedAt: String?
    public var finishedAt: String?
    public var items: [JobItem]?

    public var isActive: Bool {
        status == "queued" || status == "running" || status == "cancelling"
    }

    public var completedCount: Int {
        succeeded + failed + skipped + unavailable
    }

    public var progressFraction: Double {
        if let totals = transfer?.totals, totals.progress > 0 {
            return min(1.0, max(0.0, totals.progress))
        }
        guard total > 0 else { return status == "completed" ? 1.0 : 0.0 }
        return min(1.0, max(0.0, Double(completedCount) / Double(total)))
    }

    public init(
        id: String,
        url: String,
        title: String? = nil,
        transfer: JobTransfer? = nil,
        quality: String = "alac",
        existingPolicy: String = "skip",
        status: String = "queued",
        attempt: Int = 1,
        total: Int = 0,
        succeeded: Int = 0,
        failed: Int = 0,
        skipped: Int = 0,
        unavailable: Int = 0,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        createdAt: String? = nil,
        updatedAt: String? = nil,
        startedAt: String? = nil,
        finishedAt: String? = nil,
        items: [JobItem]? = nil
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.transfer = transfer
        self.quality = quality
        self.existingPolicy = existingPolicy
        self.status = status
        self.attempt = attempt
        self.total = total
        self.succeeded = succeeded
        self.failed = failed
        self.skipped = skipped
        self.unavailable = unavailable
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.items = items
    }
}

public struct JobLocation: Codable, Sendable, Equatable {
    public var file: String?
    public var path: String?
    public var directory: String?
    public var exists: Bool?
    public var isDirectory: Bool?

    public var resolvedPath: String? {
        if let file, !file.isEmpty { return file }
        if let path, !path.isEmpty { return path }
        if let directory, !directory.isEmpty { return directory }
        return nil
    }

    public init(file: String? = nil, path: String? = nil, directory: String? = nil, exists: Bool? = nil, isDirectory: Bool? = nil) {
        self.file = file
        self.path = path
        self.directory = directory
        self.exists = exists
        self.isDirectory = isDirectory
    }
}

public struct JobsListResponse: Codable, Sendable, Equatable {
    public var jobs: [Job]

    public init(jobs: [Job] = []) {
        self.jobs = jobs
    }

    public init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            self.jobs = try container.decodeIfPresent([Job].self, forKey: .jobs) ?? []
        } else {
            self.jobs = (try? [Job](from: decoder)) ?? []
        }
    }
}

public struct JobItemsResponse: Codable, Sendable, Equatable {
    public var items: [JobItem]
    public var total: Int?
    public var offset: Int?
    public var limit: Int?
    public var nextOffset: Int?

    public init(items: [JobItem] = [], total: Int? = nil, offset: Int? = nil, limit: Int? = nil, nextOffset: Int? = nil) {
        self.items = items
        self.total = total
        self.offset = offset
        self.limit = limit
        self.nextOffset = nextOffset
    }
}

public struct CreateJobsRequest: Codable, Sendable, Equatable {
    public var urls: [String]
    public var titles: [String]?
    public var quality: String
    public var existingPolicy: String

    public init(urls: [String], titles: [String]? = nil, quality: String = "alac", existingPolicy: String = "skip") {
        self.urls = urls
        self.titles = titles
        self.quality = quality
        self.existingPolicy = existingPolicy
    }
}

public struct CreateJobsResponse: Codable, Sendable, Equatable {
    public var jobs: [Job]

    public init(jobs: [Job] = []) {
        self.jobs = jobs
    }

    public init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            if let jobs = try container.decodeIfPresent([Job].self, forKey: .jobs) {
                self.jobs = jobs
                return
            }
        }
        if let single = try? Job(from: decoder) {
            self.jobs = [single]
        } else {
            self.jobs = []
        }
    }
}

public struct QueueCapability: Codable, Sendable, Equatable {
    public var state: String
    public var errorCode: String?

    public init(state: String = "ready", errorCode: String? = nil) {
        self.state = state
        self.errorCode = errorCode
    }
}

public struct QualityCapability: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String?
    public var available: Bool?
    public var reason: String?
    public var action: String?

    public init(id: String = "", label: String? = nil, available: Bool? = nil, reason: String? = nil, action: String? = nil) {
        self.id = id
        self.label = label
        self.available = available
        self.reason = reason
        self.action = action
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, available, reason, action
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.label = try c.decodeIfPresent(String.self, forKey: .label)
        self.available = try c.decodeIfPresent(Bool.self, forKey: .available)
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason)
        self.action = try c.decodeIfPresent(String.self, forKey: .action)
    }
}

public struct WrapperStatus: Codable, Sendable, Equatable {
    public var status: String?
    public var loginCompleted: Bool?
    public var ready: Bool?
    public var state: String?
    public var needs2FA: Bool?
    public var region: String?
    public var message: String?

    public init(status: String? = nil, loginCompleted: Bool? = nil, ready: Bool? = nil, state: String? = nil, needs2FA: Bool? = nil, region: String? = nil, message: String? = nil) {
        self.status = status
        self.loginCompleted = loginCompleted
        self.ready = ready
        self.state = state
        self.needs2FA = needs2FA
        self.region = region
        self.message = message
    }
}

public struct CapabilitiesResponse: Codable, Sendable, Equatable {
    public var queue: QueueCapability?
    public var qualities: [QualityCapability]?
    public var wrapper: WrapperStatus?
    public var defaultQuality: String?
    public var maxConcurrency: Int?
    public var jobExecutorConfigured: Bool?

    public init(
        queue: QueueCapability? = nil,
        qualities: [QualityCapability]? = nil,
        wrapper: WrapperStatus? = nil,
        defaultQuality: String? = nil,
        maxConcurrency: Int? = nil,
        jobExecutorConfigured: Bool? = nil
    ) {
        self.queue = queue
        self.qualities = qualities
        self.wrapper = wrapper
        self.defaultQuality = defaultQuality
        self.maxConcurrency = maxConcurrency
        self.jobExecutorConfigured = jobExecutorConfigured
    }

    private enum CodingKeys: String, CodingKey {
        case queue, qualities, wrapper, defaultQuality, maxConcurrency, jobExecutorConfigured
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.queue = try c.decodeIfPresent(QueueCapability.self, forKey: .queue)
        self.wrapper = try c.decodeIfPresent(WrapperStatus.self, forKey: .wrapper)
        self.defaultQuality = try c.decodeIfPresent(String.self, forKey: .defaultQuality)
        self.maxConcurrency = try c.decodeIfPresent(Int.self, forKey: .maxConcurrency)
        self.jobExecutorConfigured = try c.decodeIfPresent(Bool.self, forKey: .jobExecutorConfigured)
        if let arr = try? c.decodeIfPresent([QualityCapability].self, forKey: .qualities) {
            self.qualities = arr
        } else if let dict = try? c.decodeIfPresent([String: QualityCapability].self, forKey: .qualities) {
            self.qualities = dict.keys.sorted().map { key in
                var item = dict[key] ?? QualityCapability(id: key)
                if item.id.isEmpty { item.id = key }
                return item
            }
        } else {
            self.qualities = nil
        }
    }
}

public struct DownloadPreferences: Codable, Sendable, Equatable {
    public var downloadRegion: String
    public var metadataRegion: String
    public var lyricsRegion: String
    public var language: String
    public var saveLyrics: Bool
    public var embedLyrics: Bool
    public var lyricsType: String
    public var lyricsFormat: String
    public var embedCover: Bool
    public var coverFormat: String
    public var coverSize: String
    public var saveArtistCover: Bool
    public var saveAnimatedArtwork: Bool
    public var useSongInfoForPlaylist: Bool
    public var alacMax: Int
    public var mvMax: Int
    public var songFileFormat: String
    public var folderFormat: String?

    public static let `default` = DownloadPreferences(
        downloadRegion: "us",
        metadataRegion: "us",
        lyricsRegion: "us",
        language: "en-US",
        saveLyrics: true,
        embedLyrics: true,
        lyricsType: "lyrics",
        lyricsFormat: "lrc",
        embedCover: true,
        coverFormat: "jpg",
        coverSize: "5000x5000",
        saveArtistCover: false,
        saveAnimatedArtwork: false,
        useSongInfoForPlaylist: false,
        alacMax: 192000,
        mvMax: 2160,
        songFileFormat: "{SongNumer}. {SongName}",
        folderFormat: ""
    )

    public init(
        downloadRegion: String,
        metadataRegion: String,
        lyricsRegion: String,
        language: String,
        saveLyrics: Bool,
        embedLyrics: Bool,
        lyricsType: String,
        lyricsFormat: String,
        embedCover: Bool,
        coverFormat: String,
        coverSize: String,
        saveArtistCover: Bool,
        saveAnimatedArtwork: Bool,
        useSongInfoForPlaylist: Bool,
        alacMax: Int,
        mvMax: Int,
        songFileFormat: String,
        folderFormat: String? = nil
    ) {
        self.downloadRegion = downloadRegion
        self.metadataRegion = metadataRegion
        self.lyricsRegion = lyricsRegion
        self.language = language
        self.saveLyrics = saveLyrics
        self.embedLyrics = embedLyrics
        self.lyricsType = lyricsType
        self.lyricsFormat = lyricsFormat
        self.embedCover = embedCover
        self.coverFormat = coverFormat
        self.coverSize = coverSize
        self.saveArtistCover = saveArtistCover
        self.saveAnimatedArtwork = saveAnimatedArtwork
        self.useSongInfoForPlaylist = useSongInfoForPlaylist
        self.alacMax = alacMax
        self.mvMax = mvMax
        self.songFileFormat = songFileFormat
        self.folderFormat = folderFormat
    }
}

public struct DownloadPreferencesResponse: Codable, Sendable, Equatable {
    public var preferences: DownloadPreferences
    public var defaults: DownloadPreferences?
    public var overridden: Bool?

    public init(preferences: DownloadPreferences, defaults: DownloadPreferences? = nil, overridden: Bool? = nil) {
        self.preferences = preferences
        self.defaults = defaults
        self.overridden = overridden
    }

    private enum CodingKeys: String, CodingKey {
        case settings
        case preferences
        case defaults
        case overridden
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let prefs = try c.decodeIfPresent(DownloadPreferences.self, forKey: .settings)
            ?? c.decodeIfPresent(DownloadPreferences.self, forKey: .preferences) {
            self.preferences = prefs
            self.defaults = try c.decodeIfPresent(DownloadPreferences.self, forKey: .defaults)
            self.overridden = try c.decodeIfPresent(Bool.self, forKey: .overridden)
        } else {
            self.preferences = try DownloadPreferences(from: decoder)
            self.defaults = nil
            self.overridden = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(preferences, forKey: .settings)
        try c.encodeIfPresent(defaults, forKey: .defaults)
        try c.encodeIfPresent(overridden, forKey: .overridden)
    }
}

public struct DownloadConcurrencyResponse: Codable, Sendable, Equatable {
    public var concurrency: Int
    public var defaultConcurrency: Int?
    public var min: Int?
    public var max: Int?
    public var overridden: Bool?

    public init(
        concurrency: Int,
        defaultConcurrency: Int? = nil,
        min: Int? = nil,
        max: Int? = nil,
        overridden: Bool? = nil
    ) {
        self.concurrency = concurrency
        self.defaultConcurrency = defaultConcurrency
        self.min = min
        self.max = max
        self.overridden = overridden
    }

    private enum CodingKeys: String, CodingKey {
        case downloadConcurrency
        case defaultDownloadConcurrency
        case minDownloadConcurrency
        case maxDownloadConcurrency
        case concurrency
        case defaultConcurrency
        case min
        case max
        case overridden
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.concurrency = try c.decodeIfPresent(Int.self, forKey: .downloadConcurrency)
            ?? c.decode(Int.self, forKey: .concurrency)
        self.defaultConcurrency = try c.decodeIfPresent(Int.self, forKey: .defaultDownloadConcurrency)
            ?? c.decodeIfPresent(Int.self, forKey: .defaultConcurrency)
        self.min = try c.decodeIfPresent(Int.self, forKey: .minDownloadConcurrency)
            ?? c.decodeIfPresent(Int.self, forKey: .min)
        self.max = try c.decodeIfPresent(Int.self, forKey: .maxDownloadConcurrency)
            ?? c.decodeIfPresent(Int.self, forKey: .max)
        self.overridden = try c.decodeIfPresent(Bool.self, forKey: .overridden)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(concurrency, forKey: .downloadConcurrency)
        try c.encodeIfPresent(defaultConcurrency, forKey: .defaultDownloadConcurrency)
        try c.encodeIfPresent(min, forKey: .minDownloadConcurrency)
        try c.encodeIfPresent(max, forKey: .maxDownloadConcurrency)
        try c.encodeIfPresent(overridden, forKey: .overridden)
    }
}
