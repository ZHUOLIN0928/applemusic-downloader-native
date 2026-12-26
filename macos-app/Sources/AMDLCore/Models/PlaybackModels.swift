import Foundation

public struct PlaybackStartRequest: Codable, Sendable, Equatable {
    public var id: String
    public var region: String

    public init(id: String, region: String) {
        self.id = id
        self.region = region
    }
}

public struct StreamSegment: Codable, Sendable, Equatable {
    public var start: Double
    public var duration: Double

    public init(start: Double, duration: Double) {
        self.start = start
        self.duration = duration
    }
}

public struct StreamInfo: Codable, Sendable, Equatable {
    public var mime: String
    public var duration: Double
    public var timestampOffset: Double
    public var segments: [StreamSegment]

    public init(mime: String, duration: Double, timestampOffset: Double = 0, segments: [StreamSegment]) {
        self.mime = mime
        self.duration = duration
        self.timestampOffset = timestampOffset
        self.segments = segments
    }
}

public struct PlaybackStartResponse: Codable, Sendable, Equatable {
    public var ok: Bool
    public var mode: String?
    public var streamPath: String?
    public var stream: StreamInfo?
    public var mediaPath: String?

    public init(
        ok: Bool = true,
        mode: String? = nil,
        streamPath: String? = nil,
        stream: StreamInfo? = nil,
        mediaPath: String? = nil
    ) {
        self.ok = ok
        self.mode = mode
        self.streamPath = streamPath
        self.stream = stream
        self.mediaPath = mediaPath
    }
}

public struct LyricWord: Codable, Sendable, Equatable {
    /// Start offset in milliseconds.
    public var start: Int64
    /// End offset in milliseconds.
    public var end: Int64
    public var text: String

    public init(start: Int64, end: Int64, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct LyricLine: Codable, Sendable, Equatable {
    /// Start offset in milliseconds; -1 if the source is untimed.
    public var start: Int64
    /// End offset in milliseconds (omitted when unknown).
    public var end: Int64?
    public var text: String
    public var words: [LyricWord]?

    public init(start: Int64, end: Int64? = nil, text: String, words: [LyricWord]? = nil) {
        self.start = start
        self.end = end
        self.text = text
        self.words = words
    }
}

public struct LyricsResponse: Codable, Sendable, Equatable {
    public var lines: [LyricLine]

    public init(lines: [LyricLine] = []) {
        self.lines = lines
    }

    public var isTimed: Bool {
        lines.contains { $0.start >= 0 }
    }

    public var hasSyllableTiming: Bool {
        lines.contains { !($0.words ?? []).isEmpty }
    }
}
