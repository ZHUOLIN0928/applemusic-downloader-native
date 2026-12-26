import AppKit
import Foundation
import MediaPlayer

@MainActor
public final class NowPlayingBridge {
    private weak var player: AudioPlayerEngine?
    private var isInstalled = false
    private var cachedArtworkTrackID: String?
    private var cachedArtwork: NSImage?

    public init() {}

    public func attach(to player: AudioPlayerEngine) {
        self.player = player
        player.onNowPlayingChanged = { [weak self] in
            self?.syncNowPlayingInfo()
        }
        installRemoteCommandsIfNeeded()
        syncNowPlayingInfo()
    }

    private func installRemoteCommandsIfNeeded() {
        guard !isInstalled else { return }
        isInstalled = true

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player?.nextTrack() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player?.previousTrack() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor in self?.player?.seek(to: target) }
            return .success
        }
    }

    public func syncNowPlayingInfo(artwork: NSImage? = nil) {
        guard let player else {
            update(track: nil, duration: 0, currentTime: 0, isPlaying: false, playbackRate: 0, artwork: nil)
            return
        }
        update(
            track: player.currentTrack,
            duration: player.duration,
            currentTime: player.currentTime,
            isPlaying: player.isPlaying,
            playbackRate: player.playbackRate,
            artwork: artwork ?? player.currentArtwork
        )
    }

    public func update(
        track: BrowseResource?,
        duration: TimeInterval,
        currentTime: TimeInterval,
        isPlaying: Bool,
        playbackRate: Float,
        artwork: NSImage? = nil
    ) {
        let infoCenter = MPNowPlayingInfoCenter.default()
        guard let track else {
            cachedArtworkTrackID = nil
            cachedArtwork = nil
            infoCenter.nowPlayingInfo = nil
            infoCenter.playbackState = .stopped
            return
        }

        if let artwork {
            cachedArtworkTrackID = track.id
            cachedArtwork = artwork
        } else if cachedArtworkTrackID != track.id {
            cachedArtworkTrackID = track.id
            cachedArtwork = nil
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0
        ]
        if let album = track.albumTitle, !album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let resolvedArtwork = artwork ?? cachedArtwork {
            let imageCopy = resolvedArtwork
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: imageCopy.size) { _ in
                imageCopy
            }
        }
        infoCenter.nowPlayingInfo = info
        infoCenter.playbackState = isPlaying ? .playing : .paused
    }
}
