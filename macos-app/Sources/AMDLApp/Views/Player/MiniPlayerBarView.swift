import SwiftUI
import AMDLCore

public struct MiniPlayerBarView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let store: AppStore

    @ViewState private var showQueuePopover: Bool = false
    @ViewState private var showVolumePopover: Bool = false

    public init(store: AppStore) {
        self.store = store
    }

    private var player: AudioPlayerEngine { store.player }

    public var body: some View {
        if let track = player.currentTrack {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 16) {
                    trackInfoButton(track)
                        .frame(minWidth: 190, maxWidth: 250, alignment: .leading)

                    Spacer(minLength: 8)

                    transportSection
                        .frame(maxWidth: 360)

                    Spacer(minLength: 8)

                    rightControls
                }
                .padding(.horizontal, 16)
                .frame(height: 74)
                .frame(maxWidth: 840)
                .nativeLiquidGlassPanel(cornerRadius: 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
        }
    }

    private func trackInfoButton(_ track: BrowseResource) -> some View {
        Button {
            withAnimation(AMDLTheme.motion(AMDLTheme.springEmerge, reduceMotion: reduceMotion)) {
                player.isExpandedNowPlaying = true
            }
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    RemoteArtworkView(
                        url: track.artworkURL(size: 160),
                        cornerRadius: AMDLTheme.radiusArtworkSmall,
                        maxPixelSize: 160
                    )
                    .frame(width: 52, height: 52)

                    if player.isPlaying {
                        PlayingEqualizerView(isPlaying: true, barCount: 3, color: Color.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.55))
                            )
                            .padding(3)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: player.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(track.title)
                            .font(AMDLTheme.fontBodySemibold)
                            .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                            .lineLimit(1)

                        if player.isPreviewMode {
                            Text("试听")
                                .font(AMDLTheme.fontMicro)
                                .foregroundStyle(AMDLTheme.accent(for: colorScheme))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(AMDLTheme.accent(for: colorScheme).opacity(0.14))
                                )
                        }
                    }

                    Text(track.artist)
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(SubtleCardButtonStyle(cornerRadius: 10))
        .help("展开正在播放 (⌘L)")
        .accessibilityLabel("展开正在播放：\(track.title)")
    }

    private var transportSection: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .font(AMDLTheme.iconSmall)
                        .foregroundStyle(
                            player.isShuffleEnabled
                                ? AMDLTheme.accent(for: colorScheme)
                                : AMDLTheme.secondaryText(for: colorScheme)
                        )
                }
                .buttonStyle(GhostIconButtonStyle(size: 30, filledBackground: player.isShuffleEnabled))
                .help(player.isShuffleEnabled ? "关闭随机播放 (⌥⌘S)" : "开启随机播放 (⌥⌘S)")
                .accessibilityLabel(player.isShuffleEnabled ? "关闭随机播放" : "开启随机播放")

                Button { player.previousTrack() } label: {
                    Image(systemName: "backward.fill")
                        .font(AMDLTheme.iconRegular)
                }
                .buttonStyle(GhostIconButtonStyle(size: 36))
                .help("上一首 (⌘←)")
                .accessibilityLabel("上一首")

                Button { player.togglePlayPause() } label: {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(AMDLTheme.iconLarge)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .buttonStyle(GhostIconButtonStyle(size: 38, filledBackground: player.isPlaying))
                .help(player.isPlaying ? "暂停 (Space / ⌥Space)" : "播放 (Space / ⌥Space)")
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                Button { player.nextTrack() } label: {
                    Image(systemName: "forward.fill")
                        .font(AMDLTheme.iconRegular)
                }
                .buttonStyle(GhostIconButtonStyle(size: 36))
                .help("下一首 (⌘→)")
                .accessibilityLabel("下一首")

                Button { player.cycleRepeatMode() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(AMDLTheme.iconSmall)
                        .foregroundStyle(
                            player.repeatMode == .off
                                ? AMDLTheme.secondaryText(for: colorScheme)
                                : AMDLTheme.accent(for: colorScheme)
                        )
                }
                .buttonStyle(GhostIconButtonStyle(size: 30, filledBackground: player.repeatMode != .off))
                .help(repeatHelpLabel)
                .accessibilityLabel(repeatHelpLabel)
            }

            MiniPlayerProgressSection(player: player)
        }
    }

    private var rightControls: some View {
        HStack(spacing: 4) {
            Button { showVolumePopover.toggle() } label: {
                Image(systemName: volumeSymbol)
                    .font(AMDLTheme.iconRegular)
            }
            .buttonStyle(GhostIconButtonStyle(size: 34, filledBackground: showVolumePopover))
            .popover(isPresented: $showVolumePopover, arrowEdge: .top) {
                HStack(spacing: 10) {
                    Button { player.toggleMute() } label: {
                        Image(systemName: volumeSymbol)
                            .font(AMDLTheme.iconSmall)
                    }
                    .buttonStyle(GhostIconButtonStyle(size: 26))
                    .accessibilityLabel(player.isMuted ? "取消静音" : "静音")

                    Slider(
                        value: Binding(
                            get: { Double(player.isMuted ? 0 : player.volume) },
                            set: { player.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .frame(width: 120)
                }
                .padding(14)
            }
            .help("音量")
            .accessibilityLabel("音量")

            Button {
                withAnimation(AMDLTheme.motion(AMDLTheme.springEmerge, reduceMotion: reduceMotion)) {
                    player.isExpandedNowPlaying.toggle()
                }
            } label: {
                Image(systemName: "quote.bubble")
                    .font(AMDLTheme.iconRegular)
            }
            .buttonStyle(GhostIconButtonStyle(size: 34))
            .help("歌词与播放页 (⌘L)")
            .accessibilityLabel("歌词与播放页")

            Button { showQueuePopover.toggle() } label: {
                Image(systemName: "list.bullet")
                    .font(AMDLTheme.iconRegular)
            }
            .buttonStyle(GhostIconButtonStyle(size: 34, filledBackground: showQueuePopover))
            .popover(isPresented: $showQueuePopover, arrowEdge: .top) {
                queuePopoverContent
            }
            .help("播放队列")
            .accessibilityLabel("播放队列")

            Button { player.stop() } label: {
                Image(systemName: "xmark")
                    .font(AMDLTheme.iconSmall)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
            }
            .buttonStyle(GhostIconButtonStyle(size: 30))
            .help("停止播放")
            .accessibilityLabel("停止播放")
        }
    }

    private var queuePopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("播放队列")
                    .font(AMDLTheme.fontHeadline)
                Spacer()
                if player.currentIndex + 1 < player.queue.count {
                    Button("清空待播") {
                        while player.queue.count > player.currentIndex + 1 {
                            player.removeFromQueue(at: player.queue.count - 1)
                        }
                    }
                    .buttonStyle(InlineTextButtonStyle())
                }
            }

            if player.queue.isEmpty {
                Text("队列为空")
                    .font(AMDLTheme.fontCaption)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                    .padding(.vertical, 16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, item in
                            HStack(spacing: 8) {
                                Button {
                                    player.currentIndex = idx
                                    player.play(
                                        track: item,
                                        inQueue: player.queue,
                                        region: player.currentRegion,
                                        client: store.client
                                    )
                                } label: {
                                    HStack(spacing: 8) {
                                        RemoteArtworkView(url: item.artworkURL(size: 120), cornerRadius: 6, maxPixelSize: 120)
                                            .frame(width: 34, height: 34)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.title)
                                                .font(AMDLTheme.fontFootnoteMedium)
                                                .foregroundStyle(
                                                    idx == player.currentIndex
                                                        ? AMDLTheme.accent(for: colorScheme)
                                                        : AMDLTheme.primaryText(for: colorScheme)
                                                )
                                                .lineLimit(1)
                                            Text(item.artist)
                                                .font(AMDLTheme.fontMicro)
                                                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(TrackRowButtonStyle(isSelected: idx == player.currentIndex))

                                Button {
                                    player.removeFromQueue(at: idx)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(AMDLTheme.iconSmall)
                                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                                }
                                .buttonStyle(GhostIconButtonStyle(size: 24))
                                .help("移除")
                                .accessibilityLabel("从队列移除")
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private var repeatHelpLabel: String {
        switch player.repeatMode {
        case .off: return "循环模式：关闭 (⌥⌘R)"
        case .all: return "循环模式：列表循环 (⌥⌘R)"
        case .one: return "循环模式：单曲循环 (⌥⌘R)"
        }
    }

    private var volumeSymbol: String {
        if player.isMuted || player.volume <= 0.001 { return "speaker.slash.fill" }
        if player.volume < 0.35 { return "speaker.wave.1.fill" }
        if player.volume < 0.7 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// 独立叶子视图：仅此组件读取 player.currentTime，隔离 4Hz 重绘
private struct MiniPlayerProgressSection: View {
    @Environment(\.colorScheme) private var colorScheme
    let player: AudioPlayerEngine
    @ViewState private var isScrubbing: Bool = false
    @ViewState private var scrubTime: TimeInterval = 0

    var body: some View {
        let displayed = isScrubbing ? scrubTime : player.currentTime
        let safeDuration = max(player.duration, 0.01)
        let sliderBinding = Binding<Double>(
            get: { isScrubbing ? scrubTime : player.currentTime },
            set: { scrubTime = $0 }
        )

        HStack(spacing: 8) {
            Text(Self.formatTime(displayed))
                .font(AMDLTheme.fontMicro)
                .monospacedDigit()
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                .frame(width: 36, alignment: .trailing)

            InteractiveScrubSlider(
                value: sliderBinding,
                range: 0...safeDuration
            ) { editing in
                isScrubbing = editing
                if !editing, player.duration > 0 {
                    player.seek(to: min(player.duration, max(0, scrubTime)))
                }
            }

            Text(Self.formatTime(max(0, player.duration - displayed)))
                .font(AMDLTheme.fontMicro)
                .monospacedDigit()
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                .frame(width: 36, alignment: .leading)
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
