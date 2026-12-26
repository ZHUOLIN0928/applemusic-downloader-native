import AppKit
import AVFoundation
import Foundation
import Observation

public enum RepeatMode: String, CaseIterable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

@MainActor
@Observable
public final class AudioPlayerEngine {
    public var currentTrack: BrowseResource?
    public var queue: [BrowseResource] = []
    public var currentIndex: Int = -1
    public var isPlaying: Bool = false
    public var isLoading: Bool = false
    public var currentTime: TimeInterval = 0
    public var duration: TimeInterval = 0
    public var volume: Float = 0.85
    public var isMuted: Bool = false
    public var playbackRate: Float = 1.0
    public var isPreviewMode: Bool = false
    public var playbackError: String?
    public var lyrics: LyricsResponse?
    public var currentArtwork: NSImage?
    public var activeLineIndex: Int?
    public var activeWordIndex: Int?
    public var isShuffleEnabled: Bool {
        didSet {
            defaults.set(isShuffleEnabled, forKey: Self.shuffleKey)
            onNowPlayingChanged?()
        }
    }
    public var repeatMode: RepeatMode {
        didSet {
            defaults.set(repeatMode.rawValue, forKey: Self.repeatModeKey)
            onNowPlayingChanged?()
        }
    }
    public var isExpandedNowPlaying: Bool = false {
        didSet {
            if oldValue != isExpandedNowPlaying {
                reconfigureTimeObserver()
            }
        }
    }

    public var currentRegion: String = "us"

    private static let shuffleKey = "amdl.player.shuffle"
    private static let repeatModeKey = "amdl.player.repeatMode"
    private let defaults: UserDefaults
    private let hlsProxy = LocalHLSProxy()
    private let player = AVPlayer()
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var activeClient: (any AMDLClientProtocol)?
    private var loadTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var playGeneration: UInt64 = 0

    public var onNowPlayingChanged: (@MainActor () -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isShuffleEnabled = defaults.bool(forKey: Self.shuffleKey)
        self.repeatMode = defaults.string(forKey: Self.repeatModeKey)
            .flatMap(RepeatMode.init(rawValue:)) ?? .off
        player.volume = volume
        player.isMuted = isMuted
        reconfigureTimeObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let endedID = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self,
                      let endedID,
                      let currentID = self.player.currentItem.map(ObjectIdentifier.init),
                      endedID == currentID else { return }
                self.handleTrackEnded()
            }
        }
    }

    public func play(
        track: BrowseResource,
        inQueue newQueue: [BrowseResource]? = nil,
        region: String,
        client: (any AMDLClientProtocol)?
    ) {
        loadTask?.cancel()
        lyricsTask?.cancel()
        artworkTask?.cancel()
        playGeneration &+= 1
        let generation = playGeneration

        self.activeClient = client
        self.currentRegion = region
        self.currentTrack = track
        self.currentArtwork = nil
        self.playbackError = nil
        self.isLoading = true
        self.isPlaying = false
        self.isPreviewMode = false
        self.currentTime = 0
        self.duration = track.durationSeconds
        self.lyrics = nil
        self.activeLineIndex = nil
        self.activeWordIndex = nil

        if let newQueue, !newQueue.isEmpty {
            self.queue = newQueue
            self.currentIndex = newQueue.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if let existingIndex = queue.firstIndex(where: { $0.id == track.id }) {
            self.currentIndex = existingIndex
        } else {
            self.queue = [track]
            self.currentIndex = 0
        }

        player.pause()
        player.replaceCurrentItem(with: nil)
        onNowPlayingChanged?()

        // Fetch cover artwork asynchronously for Now Playing metadata.
        if let artworkURL = track.artworkURL(size: 600) {
            artworkTask = Task { [weak self] in
                guard let data = await ArtworkCache.shared.data(for: artworkURL),
                      let image = NSImage(data: data) else { return }
                guard !Task.isCancelled, let self, self.playGeneration == generation else { return }
                self.currentArtwork = image
                self.onNowPlayingChanged?()
            }
        }

        // Fetch lyrics in parallel when client is available.
        if let client {
            let songId = track.id
            lyricsTask = Task { [weak self] in
                let fetched = try? await client.fetchLyrics(region: region, songId: songId)
                guard !Task.isCancelled, let self, self.playGeneration == generation else { return }
                self.lyrics = fetched
                self.updateActiveLyricIndices(for: self.currentTime)
            }
        }

        loadTask = Task { [weak self] in
            guard let self else { return }
            if let client {
                try? await client.stopPlayback()
                await self.hlsProxy.clearSession()
                guard !Task.isCancelled, self.playGeneration == generation else { return }

                if let startResp = try? await client.startPlayback(songId: track.id, region: region),
                   let stream = startResp.stream,
                   let streamPath = startResp.streamPath,
                   !stream.segments.isEmpty {
                    guard !Task.isCancelled, self.playGeneration == generation else { return }
                    if let playlistURL = try? await self.hlsProxy.register(
                        stream: stream,
                        streamPath: streamPath,
                        client: client
                    ) {
                        guard !Task.isCancelled, self.playGeneration == generation else { return }
                        self.duration = stream.duration
                        self.isPreviewMode = false
                        self.beginAVPlayback(url: playlistURL)
                        return
                    }
                }
            }

            // Fallback to Apple preview URL when full playback is unavailable or unauthenticated.
            guard !Task.isCancelled, self.playGeneration == generation else { return }
            if let previewStr = track.previewUrl, let previewURL = URL(string: previewStr) {
                self.isPreviewMode = true
                self.beginAVPlayback(url: previewURL)
            } else {
                self.isLoading = false
                self.isPlaying = false
                self.playbackError = "当前曲目暂无法播放"
                self.onNowPlayingChanged?()
            }
        }
    }

    private func beginAVPlayback(url: URL) {
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.volume = isMuted ? 0 : volume
        player.rate = playbackRate
        isLoading = false
        isPlaying = true
        onNowPlayingChanged?()
    }

    public func togglePlayPause() {
        guard currentTrack != nil else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.rate = playbackRate
            isPlaying = true
        }
        onNowPlayingChanged?()
    }

    public func pause() {
        player.pause()
        isPlaying = false
        onNowPlayingChanged?()
    }

    public func resume() {
        guard currentTrack != nil else { return }
        player.rate = playbackRate
        isPlaying = true
        onNowPlayingChanged?()
    }

    public func stop() {
        loadTask?.cancel()
        lyricsTask?.cancel()
        artworkTask?.cancel()
        playGeneration &+= 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        currentArtwork = nil
        activeLineIndex = nil
        activeWordIndex = nil
        let client = activeClient
        Task {
            try? await client?.stopPlayback()
            await hlsProxy.stop()
        }
        onNowPlayingChanged?()
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        currentTime = clamped
        updateActiveLyricIndices(for: clamped)
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        onNowPlayingChanged?()
    }

    public func toggleShuffle() {
        isShuffleEnabled.toggle()
    }

    public func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    private func randomOtherIndex() -> Int? {
        let candidates = queue.indices.filter { $0 != currentIndex }
        return candidates.randomElement()
    }

    public func nextTrack() {
        guard !queue.isEmpty else { return }
        if isShuffleEnabled {
            if let nextIdx = randomOtherIndex() {
                currentIndex = nextIdx
                play(track: queue[nextIdx], inQueue: queue, region: currentRegion, client: activeClient)
            } else if repeatMode == .all || repeatMode == .one {
                seek(to: 0)
                resume()
            } else {
                pause()
            }
            return
        }
        let nextIdx = currentIndex + 1
        if nextIdx < queue.count {
            currentIndex = nextIdx
            play(track: queue[nextIdx], inQueue: queue, region: currentRegion, client: activeClient)
        } else if repeatMode == .all {
            currentIndex = 0
            play(track: queue[0], inQueue: queue, region: currentRegion, client: activeClient)
        } else {
            pause()
        }
    }

    public func previousTrack() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        let prevIdx: Int
        if currentIndex > 0 {
            prevIdx = currentIndex - 1
        } else if repeatMode == .all {
            prevIdx = queue.count - 1
        } else {
            prevIdx = 0
        }
        currentIndex = prevIdx
        play(track: queue[prevIdx], inQueue: queue, region: currentRegion, client: activeClient)
    }

    public func addToQueue(_ track: BrowseResource) {
        queue.append(track)
        if currentIndex < 0 { currentIndex = 0 }
    }

    public func appendToQueue(
        _ track: BrowseResource,
        region: String,
        client: (any AMDLClientProtocol)?
    ) {
        if queue.isEmpty {
            play(track: track, inQueue: [track], region: region, client: client)
        } else {
            queue.append(track)
            if currentIndex < 0 { currentIndex = 0 }
        }
    }

    public func playNext(_ track: BrowseResource) {
        let insertIdx = min(queue.count, max(0, currentIndex + 1))
        queue.insert(track, at: insertIdx)
    }

    public func playNext(
        _ track: BrowseResource,
        region: String,
        client: (any AMDLClientProtocol)?
    ) {
        if queue.isEmpty {
            play(track: track, inQueue: [track], region: region, client: client)
            return
        }
        let startAfterCurrent = max(0, currentIndex + 1)
        if startAfterCurrent < queue.count {
            for idx in stride(from: queue.count - 1, through: startAfterCurrent, by: -1) {
                if queue[idx].id == track.id {
                    queue.remove(at: idx)
                }
            }
        }
        let insertIdx = min(queue.count, startAfterCurrent)
        queue.insert(track, at: insertIdx)
    }

    public func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index) else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        } else if index == currentIndex {
            currentIndex = min(currentIndex, queue.count - 1)
        }
    }

    public func moveQueueItem(from source: Int, to destination: Int) {
        guard queue.indices.contains(source), source != destination else { return }
        let boundedDest = max(0, min(queue.count - 1, destination))
        let item = queue.remove(at: source)
        queue.insert(item, at: boundedDest)
        if currentIndex == source {
            currentIndex = boundedDest
        } else if source < currentIndex && boundedDest >= currentIndex {
            currentIndex -= 1
        } else if source > currentIndex && boundedDest <= currentIndex {
            currentIndex += 1
        }
    }

    public func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        volume = clamped
        if clamped > 0 { isMuted = false }
        player.volume = isMuted ? 0 : clamped
    }

    public func toggleMute() {
        isMuted.toggle()
        player.volume = isMuted ? 0 : volume
    }

    public func setRate(_ rate: Float) {
        let clamped = max(0.5, min(2.0, rate))
        playbackRate = clamped
        if isPlaying {
            player.rate = clamped
        }
        onNowPlayingChanged?()
    }

    func handleTrackEnded() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        if isShuffleEnabled {
            if let nextIdx = randomOtherIndex() {
                currentIndex = nextIdx
                play(track: queue[nextIdx], inQueue: queue, region: currentRegion, client: activeClient)
            } else if repeatMode == .all {
                seek(to: 0)
                resume()
            } else {
                isPlaying = false
                currentTime = duration
                onNowPlayingChanged?()
            }
            return
        }
        if currentIndex + 1 < queue.count {
            nextTrack()
        } else if repeatMode == .all {
            currentIndex = 0
            play(track: queue[0], inQueue: queue, region: currentRegion, client: activeClient)
        } else {
            isPlaying = false
            currentTime = duration
            onNowPlayingChanged?()
        }
    }

    private func reconfigureTimeObserver() {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        let hz: Double = isExpandedNowPlaying ? 20.0 : 4.0
        let interval = CMTime(seconds: 1.0 / hz, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                let secs = time.seconds
                guard secs.isFinite, secs >= 0 else { return }
                self.currentTime = secs
                if let itemDuration = self.player.currentItem?.duration.seconds,
                   itemDuration.isFinite,
                   itemDuration > 0,
                   abs(self.duration - itemDuration) > 0.01 {
                    self.duration = itemDuration
                }
                self.updateActiveLyricIndices(for: secs)
            }
        }
    }

    /// Computes active line and syllable word indices for a playback timestamp (seconds).
    public static func activeLyricPosition(
        in lyrics: LyricsResponse?,
        atSeconds seconds: TimeInterval
    ) -> (lineIndex: Int?, wordIndex: Int?) {
        guard let lines = lyrics?.lines, !lines.isEmpty else {
            return (nil, nil)
        }
        let ms = Int64((seconds * 1000.0).rounded())
        var low = 0
        var high = lines.count - 1
        var activeLine: Int?
        while low <= high {
            let mid = (low + high) / 2
            let start = lines[mid].start
            if start < 0 {
                low = mid + 1
            } else if start <= ms {
                activeLine = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let lineIdx = activeLine else {
            return (nil, nil)
        }
        guard let words = lines[lineIdx].words, !words.isEmpty else {
            return (lineIdx, nil)
        }
        var activeWord: Int?
        for (wIdx, word) in words.enumerated() {
            if ms >= word.start && ms <= word.end {
                activeWord = wIdx
                break
            }
            if ms > word.end {
                activeWord = wIdx
            }
        }
        return (lineIdx, activeWord)
    }

    public func updateActiveLyricIndices(for seconds: TimeInterval) {
        let pos = Self.activeLyricPosition(in: lyrics, atSeconds: seconds)
        if activeLineIndex != pos.lineIndex { activeLineIndex = pos.lineIndex }
        if activeWordIndex != pos.wordIndex { activeWordIndex = pos.wordIndex }
    }
}
