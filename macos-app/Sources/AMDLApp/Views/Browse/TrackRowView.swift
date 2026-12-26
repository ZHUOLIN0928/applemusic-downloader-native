import AMDLCore
import AppKit
import SwiftUI

public struct TrackRowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: BrowseResource
    var queue: [BrowseResource]? = nil
    var showArtwork: Bool = true
    var showAlbum: Bool = false
    var indexNumber: Int? = nil
    let store: AppStore
    @ViewState private var isHovered: Bool = false

    public init(
        track: BrowseResource,
        queue: [BrowseResource]? = nil,
        showArtwork: Bool = true,
        showAlbum: Bool = false,
        indexNumber: Int? = nil,
        store: AppStore
    ) {
        self.track = track
        self.queue = queue
        self.showArtwork = showArtwork
        self.showAlbum = showAlbum
        self.indexNumber = indexNumber
        self.store = store
    }

    private var isCurrentTrack: Bool {
        store.player.currentTrack?.id == track.id
    }

    private var isExplicit: Bool {
        track.contentRating?.lowercased() == "explicit"
    }

    private var isLossless: Bool {
        guard let variants = track.audioVariants else { return false }
        return variants.contains { $0.localizedCaseInsensitiveContains("lossless") }
    }

    private var formattedDuration: String {
        let totalSeconds = Int(track.durationSeconds.rounded())
        guard totalSeconds > 0 else { return "" }
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private var subtitleText: String {
        if showAlbum, let album = track.albumTitle, !album.isEmpty {
            return track.artist.isEmpty ? album : "\(track.artist) · \(album)"
        }
        return track.artist
    }

    public var body: some View {
        let rowBg: Color = isCurrentTrack
            ? AMDLTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.10)
            : (isHovered ? AMDLTheme.primaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.08 : 0.05) : .clear)

        HStack(spacing: 14) {
            leadingAccessory

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(AMDLTheme.fontBodyMedium)
                        .foregroundStyle(isCurrentTrack ? AMDLTheme.accent(for: colorScheme) : AMDLTheme.primaryText(for: colorScheme))
                        .lineLimit(1)

                    if isExplicit {
                        badgePill("E")
                    }
                    if isLossless {
                        badgePill("无损")
                    }
                }

                if !subtitleText.isEmpty {
                    Text(subtitleText)
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 10)

            if isHovered || isCurrentTrack {
                HStack(spacing: 6) {
                    Button {
                        if isCurrentTrack {
                            store.player.togglePlayPause()
                        } else {
                            playTrack()
                        }
                    } label: {
                        Image(systemName: isCurrentTrack && store.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(AMDLTheme.iconSmall)
                            .foregroundStyle(isCurrentTrack ? AMDLTheme.accent(for: colorScheme) : AMDLTheme.primaryText(for: colorScheme))
                    }
                    .buttonStyle(GhostIconButtonStyle(size: 32))
                    .help(isCurrentTrack && store.player.isPlaying ? "暂停" : "播放")
                    .accessibilityLabel(isCurrentTrack && store.player.isPlaying ? "暂停 \(track.title)" : "播放 \(track.title)")

                    if track.downloadable && !track.url.isEmpty {
                        Button {
                            enqueueDownload()
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .font(AMDLTheme.iconRegular)
                                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        }
                        .buttonStyle(GhostIconButtonStyle(size: 32))
                        .help("下载曲目")
                        .accessibilityLabel("下载 \(track.title)")
                    }
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            }

            if !formattedDuration.isEmpty {
                Text(formattedDuration)
                    .font(AMDLTheme.fontMono)
                    .monospacedDigit()
                    .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                    .frame(width: 48, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 58)
        .background(RoundedRectangle(cornerRadius: AMDLTheme.radiusControl, style: .continuous).fill(rowBg))
        .contentShape(RoundedRectangle(cornerRadius: AMDLTheme.radiusControl, style: .continuous))
        .onTapGesture {
            playTrack()
        }
        .onHover { hovering in
            withAnimation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(track.title)，\(subtitleText)")
        .contextMenu {
            Button("立即播放") { playTrack() }
            Button("下一首播放") {
                store.player.playNext(track, region: store.catalog.region, client: store.client)
                store.toast.show("已设为下一首播放", style: .info)
            }
            Button("加入待播队列") {
                store.player.appendToQueue(track, region: store.catalog.region, client: store.client)
                store.toast.show("已加入待播队列", style: .info)
            }
            Divider()
            if track.downloadable && !track.url.isEmpty {
                Button("下载此曲目") { enqueueDownload() }
            }
            if !track.url.isEmpty {
                Button("拷贝 Apple Music 链接") { copyLink() }
            }
        }
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(AMDLTheme.fontMicro)
            .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(AMDLTheme.elevatedSurface(for: colorScheme))
            )
    }

    @ViewBuilder
    private var leadingAccessory: some View {
        if showArtwork {
            ZStack {
                RemoteArtworkView(
                    url: track.artworkURL(size: 160),
                    cornerRadius: 8
                )
                .frame(width: 48, height: 48)

                if isCurrentTrack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.46))
                        .frame(width: 48, height: 48)
                    PlayingEqualizerView(
                        isPlaying: store.player.isPlaying,
                        barCount: 3,
                        color: .white
                    )
                }
            }
        } else {
            ZStack {
                if isCurrentTrack {
                    PlayingEqualizerView(
                        isPlaying: store.player.isPlaying,
                        barCount: 3,
                        color: AMDLTheme.accent(for: colorScheme)
                    )
                } else {
                    let displayNum = indexNumber ?? track.trackNumber
                    Text(displayNum.map(String.init) ?? "")
                        .font(AMDLTheme.fontFootnote)
                        .monospacedDigit()
                        .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                }
            }
            .frame(width: 30, alignment: .center)
        }
    }

    private func playTrack() {
        store.player.play(
            track: track,
            inQueue: queue,
            region: store.catalog.region,
            client: store.client
        )
    }

    private func enqueueDownload() {
        Task {
            await store.downloads.enqueue(urls: [track.url], titles: [track.title])
        }
    }

    private func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(track.url, forType: .string)
        store.toast.show("已复制链接", style: .success)
    }
}
