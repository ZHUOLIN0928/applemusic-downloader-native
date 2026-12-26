import SwiftUI
import AMDLCore

public struct LyricsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let player: AudioPlayerEngine

    @ViewState private var autoFollowEnabled: Bool = true
    @ViewState private var isProgrammaticScroll: Bool = false
    @ViewState private var scrollResetTask: Task<Void, Never>?

    public init(player: AudioPlayerEngine) {
        self.player = player
    }

    private var lines: [LyricLine] {
        player.lyrics?.lines ?? []
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            if lines.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(AMDLTheme.iconEmpty)
                        .foregroundStyle(Color.white.opacity(0.45))
                    Text("暂无歌词")
                        .font(AMDLTheme.fontTitle3)
                        .foregroundStyle(Color.white.opacity(0.68))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 26) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                lyricLineRow(index: index, line: line)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 120)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .nativeSoftVerticalEdgeBlur()
                    .forceOverlayScrollbars()
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6).onChanged { _ in
                            if !isProgrammaticScroll && autoFollowEnabled {
                                autoFollowEnabled = false
                            }
                        }
                    )
                    .onChange(of: player.activeLineIndex) { _, newIndex in
                        guard autoFollowEnabled, let newIndex, lines.indices.contains(newIndex) else { return }
                        scrollToLine(newIndex, proxy: proxy)
                    }
                    .overlay(alignment: .bottom) {
                        if !autoFollowEnabled, let activeIdx = player.activeLineIndex {
                            Button {
                                autoFollowEnabled = true
                                scrollToLine(activeIdx, proxy: proxy)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.down.to.line")
                                        .font(AMDLTheme.iconSmall)
                                    Text("回到当前歌词")
                                        .font(AMDLTheme.fontFootnoteMedium)
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                            }
                            .buttonStyle(FloatingGlassControlButtonStyle(size: 36, clear: false))
                            .padding(.bottom, 22)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                }
            }
        }
        .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: autoFollowEnabled)
        .onDisappear {
            scrollResetTask?.cancel()
            scrollResetTask = nil
        }
    }

    private func lyricLineRow(index: Int, line: LyricLine) -> some View {
        let activeIdx = player.activeLineIndex
        let isActive = (activeIdx == index)
        let distance = activeIdx.map { abs($0 - index) } ?? 0
        let isTimed = line.start >= 0
        let inactiveOpacity: Double = distance == 1 ? 0.52 : (distance == 2 ? 0.36 : 0.24)

        return Button {
            guard isTimed else { return }
            autoFollowEnabled = true
            player.seek(to: Double(line.start) / 1000.0)
        } label: {
            Group {
                if let words = line.words, !words.isEmpty, isActive {
                    ActiveLyricSyllableText(player: player, words: words)
                } else {
                    Text(line.text)
                        .font(isActive ? AMDLTheme.fontLyricActive : AMDLTheme.fontLyricInactive)
                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(inactiveOpacity))
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .padding(.horizontal, 10)
            .scaleEffect((isActive || reduceMotion) ? 1.0 : 0.94, anchor: .leading)
            .animation(
                AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion),
                value: activeIdx
            )
        }
        .buttonStyle(SubtleCardButtonStyle(cornerRadius: 12))
        .disabled(!isTimed)
    }

    private func scrollToLine(_ index: Int, proxy: ScrollViewProxy) {
        scrollResetTask?.cancel()
        isProgrammaticScroll = true
        withAnimation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion)) {
            proxy.scrollTo(index, anchor: .center)
        }
        scrollResetTask = Task {
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }
            isProgrammaticScroll = false
        }
    }
}

/// 独立叶子视图：仅在当前活跃逐字歌词行订阅 player.currentTime
private struct ActiveLyricSyllableText: View {
    let player: AudioPlayerEngine
    let words: [LyricWord]

    var body: some View {
        let nowMs = player.currentTime * 1000.0
        words.reduce(Text("")) { partial, word in
            let progress: Double
            if nowMs >= Double(word.end) {
                progress = 1.0
            } else if nowMs <= Double(word.start) {
                progress = 0.0
            } else {
                let span = max(1.0, Double(word.end - word.start))
                progress = (nowMs - Double(word.start)) / span
            }
            let opacity = 0.38 + 0.62 * progress
            let segment = Text(word.text)
                .font(AMDLTheme.fontLyricActive)
                .foregroundStyle(Color.white.opacity(opacity))
            return Text("\(partial)\(segment)")
        }
    }
}
