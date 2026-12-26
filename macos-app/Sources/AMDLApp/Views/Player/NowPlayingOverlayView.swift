import AMDLCore
import AppKit
import CoreImage
import ImageIO
import SwiftUI

public struct NowPlayingOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let store: AppStore

    @ViewState private var backdropDrift: Bool = false
    @ViewState private var ambientImage: NSImage?

    private static let rateOptions: [LiquidGlassMenuOption<Float>] = [
        LiquidGlassMenuOption(title: "0.5x", value: 0.5),
        LiquidGlassMenuOption(title: "0.75x", value: 0.75),
        LiquidGlassMenuOption(title: "1x", value: 1.0),
        LiquidGlassMenuOption(title: "1.25x", value: 1.25),
        LiquidGlassMenuOption(title: "1.5x", value: 1.5),
        LiquidGlassMenuOption(title: "2x", value: 2.0)
    ]

    public init(store: AppStore) {
        self.store = store
    }

    private var player: AudioPlayerEngine { store.player }

    private var rateBinding: Binding<Float> {
        Binding(
            get: { player.playbackRate },
            set: { player.setRate($0) }
        )
    }

    public var body: some View {
        GeometryReader { geo in
            let artworkSize = min(380, max(220, geo.size.height - 340))
            let columnWidth = max(300, min(400, artworkSize + 20))

            ZStack {
                ambientBackground

                VStack(spacing: 0) {
                    topBar

                    HStack(alignment: .center, spacing: geo.size.width < 1180 ? 40 : 64) {
                        leftPlayerColumn(artworkSize: artworkSize)
                            .frame(width: columnWidth)

                        LyricsView(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, geo.size.width < 1180 ? 36 : 60)
                    .padding(.bottom, max(24, min(44, geo.size.height * 0.045)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                backdropDrift = true
            }
        }
        .task(id: player.currentTrack?.id) {
            await loadPreblurredBackdrop()
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private var ambientBackground: some View {
        let shouldDrift = backdropDrift && player.isPlaying && !reduceMotion
        return ZStack {
            Color(hex: 0x0F0F12)
            if let ambientImage {
                Image(nsImage: ambientImage)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(shouldDrift ? 1.24 : 1.12)
                    .opacity(0.72)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [Color.black.opacity(0.32), Color.black.opacity(0.64)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(AMDLTheme.iconSmall)
                    Text("收起")
                        .font(AMDLTheme.fontFootnoteMedium)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 16)
                .frame(height: 36)
            }
            .buttonStyle(FloatingGlassControlButtonStyle(size: 36, clear: true))
            .help("收起正在播放 (Esc)")
            .accessibilityLabel("收起正在播放")

            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.top, 22)
        .padding(.bottom, 8)
    }

    private func leftPlayerColumn(artworkSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: artworkSize < 280 ? 16 : 22) {
            RemoteArtworkView(
                url: player.currentTrack?.artworkURL(size: 900),
                cornerRadius: 20,
                maxPixelSize: 900
            )
            .frame(width: artworkSize, height: artworkSize)
            .scaleEffect((player.isPlaying || reduceMotion) ? 1.0 : 0.93)
            .animation(
                AMDLTheme.motion(AMDLTheme.springPlayArt, reduceMotion: reduceMotion),
                value: player.isPlaying
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(player.currentTrack?.title ?? "")
                        .font(AMDLTheme.fontTitle2)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)

                    if player.isPreviewMode {
                        Text("试听")
                            .font(AMDLTheme.fontMicro)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule(style: .continuous).fill(AMDLTheme.accent(for: .dark)))
                    }
                }

                Text(player.currentTrack?.artist ?? "")
                    .font(AMDLTheme.fontHeadline)
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(1)
            }

            NowPlayingProgressSection(player: player)

            HStack(spacing: 18) {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .font(AMDLTheme.iconRegular)
                        .foregroundStyle(player.isShuffleEnabled ? AMDLTheme.accent(for: .dark) : Color.white.opacity(0.62))
                }
                .buttonStyle(FloatingGlassControlButtonStyle(isCircle: true, size: 38, clear: true))
                .help(player.isShuffleEnabled ? "关闭随机播放 (⌥⌘S)" : "开启随机播放 (⌥⌘S)")
                .accessibilityLabel(player.isShuffleEnabled ? "关闭随机播放" : "开启随机播放")

                Spacer(minLength: 4)

                Button { player.previousTrack() } label: {
                    Image(systemName: "backward.fill")
                        .font(AMDLTheme.iconActionLarge)
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(GhostIconButtonStyle(size: 46))
                .accessibilityLabel("上一首")

                Button { player.togglePlayPause() } label: {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(Color.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(AMDLTheme.iconEmpty)
                            .foregroundStyle(Color.white)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .buttonStyle(FloatingGlassControlButtonStyle(isCircle: true, size: 64, clear: true))
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                Button { player.nextTrack() } label: {
                    Image(systemName: "forward.fill")
                        .font(AMDLTheme.iconActionLarge)
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(GhostIconButtonStyle(size: 46))
                .accessibilityLabel("下一首")

                Spacer(minLength: 4)

                Button { player.cycleRepeatMode() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(AMDLTheme.iconRegular)
                        .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.62) : AMDLTheme.accent(for: .dark))
                }
                .buttonStyle(FloatingGlassControlButtonStyle(isCircle: true, size: 38, clear: true))
                .help(repeatHelpLabel)
                .accessibilityLabel(repeatHelpLabel)
            }

            HStack(spacing: 12) {
                Button { player.toggleMute() } label: {
                    Image(systemName: volumeSymbol)
                        .font(AMDLTheme.iconRegular)
                        .foregroundStyle(Color.white.opacity(0.84))
                }
                .buttonStyle(GhostIconButtonStyle(size: 30))
                .accessibilityLabel(player.isMuted ? "取消静音" : "静音")

                Slider(
                    value: Binding(
                        get: { Double(player.isMuted ? 0 : player.volume) },
                        set: { player.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(Color.white)

                LiquidGlassMenuPicker(
                    selection: rateBinding,
                    options: Self.rateOptions
                )
                .help("播放倍速")
                .accessibilityLabel("播放倍速")
            }
        }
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

    private func dismiss() {
        withAnimation(AMDLTheme.motion(AMDLTheme.springRecede, reduceMotion: reduceMotion)) {
            player.isExpandedNowPlaying = false
        }
    }

    private func loadPreblurredBackdrop() async {
        guard let url = player.currentTrack?.artworkURL(size: 300) else {
            ambientImage = nil
            return
        }
        guard let data = await ArtworkCache.shared.data(for: url), !Task.isCancelled else { return }
        let cgImage = await Task.detached(priority: .utility) {
            Self.makePreblurredCGImage(from: data)
        }.value
        guard !Task.isCancelled else { return }
        let rendered = cgImage.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        withAnimation(AMDLTheme.motion(AMDLTheme.springQuickFade, reduceMotion: reduceMotion)) {
            ambientImage = rendered
        }
    }

    private nonisolated static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private nonisolated static func makePreblurredCGImage(from data: Data) -> CGImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return nil }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 96
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else { return nil }
        let input = CIImage(cgImage: cgThumb)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(14.0, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return ciContext.createCGImage(output, from: input.extent)
    }
}

/// 独立叶子视图：仅此组件读取 player.currentTime，隔离 20Hz 重绘
private struct NowPlayingProgressSection: View {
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

        VStack(spacing: 6) {
            InteractiveScrubSlider(
                value: sliderBinding,
                range: 0...safeDuration
            ) { editing in
                isScrubbing = editing
                if !editing, player.duration > 0 {
                    player.seek(to: min(player.duration, max(0, scrubTime)))
                }
            }

            HStack {
                Text(Self.formatTime(displayed))
                    .font(AMDLTheme.fontMicro)
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.72))
                Spacer()
                Text(Self.formatTime(player.duration))
                    .font(AMDLTheme.fontMicro)
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.72))
            }
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
