import AMDLCore
import AppKit
import SwiftUI

public struct BrowseHomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: AppStore
    let section: AppSection

    public init(store: AppStore, section: AppSection) {
        self.store = store
        self.section = section
    }

    private var response: BrowseResponse? {
        switch section {
        case .home: return store.catalog.homeData
        case .discover: return store.catalog.discoverData
        case .library: return store.catalog.libraryPlaylists
        default: return nil
        }
    }

    private var pageTitle: String {
        switch section {
        case .home: return "主页"
        case .discover: return "新发现"
        case .library: return "我的歌单"
        default: return "浏览"
        }
    }

    public var body: some View {
        Group {
            if (store.runtimeState.isStarting || store.catalog.isLoading) && response == nil {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.regular)
                    Text(store.runtimeState.isStarting ? "正在启动原生运行环境..." : "正在加载...")
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.catalog.errorMessage, response == nil {
                AMDLEmptyStateView(symbol: "exclamationmark.triangle", title: error, actionTitle: "重试") {
                    reload()
                }
            } else if let response, !response.groups.isEmpty {
                let firstEditorialIndex = (section == .discover || section == .home)
                    ? response.groups.firstIndex(where: { !isTrackGroup($0) && !$0.items.isEmpty })
                    : nil

                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 36) {
                        Text(pageTitle)
                            .font(AMDLTheme.fontDisplay)
                            .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                            .padding(.horizontal, 36)

                        ForEach(Array(response.groups.enumerated()), id: \.element.id) { idx, group in
                            BrowseGroupSectionView(
                                group: group,
                                isFeaturedHero: idx == firstEditorialIndex,
                                store: store
                            )
                        }
                    }
                    .padding(.top, 94)
                    .padding(.bottom, 128)
                }
                .nativeSoftVerticalEdgeBlur()
                .forceOverlayScrollbars(topInset: 72)
            } else {
                AMDLEmptyStateView(
                    symbol: section == .library ? "music.note.list" : "music.note",
                    title: section == .library ? "暂无歌单" : "暂无内容",
                    actionTitle: "刷新"
                ) { reload() }
            }
        }
        .task(id: section) {
            if response == nil { reload() }
        }
    }

    private func reload() {
        Task {
            switch section {
            case .home: await store.catalog.loadHome()
            case .discover: await store.catalog.loadDiscover()
            case .library: await store.catalog.loadLibrary()
            default: break
            }
        }
    }
}

private func isTrackGroup(_ group: BrowseGroup) -> Bool {
    let type = group.type.lowercased()
    if type == "songs" || type == "tracks" || type == "library-songs" { return true }
    return !group.items.isEmpty && group.items.allSatisfy {
        let itemType = $0.type.lowercased()
        return itemType == "songs" || itemType == "tracks" || itemType == "library-songs"
    }
}

private struct BrowseGroupSectionView: View {
    @Environment(\.colorScheme) private var colorScheme
    let group: BrowseGroup
    let isFeaturedHero: Bool
    let store: AppStore

    private let songColumns = [
        GridItem(.flexible(minimum: 280), spacing: 20),
        GridItem(.flexible(minimum: 280), spacing: 20)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title = group.title, !title.isEmpty {
                HStack(spacing: 8) {
                    Text(title)
                        .font(AMDLTheme.fontTitle3)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let recId = group.recommendationId, !recId.isEmpty {
                        Button {
                            Task { await store.catalog.pushRoute(.recommendation(id: recId, title: title)) }
                        } label: {
                            HStack(spacing: 3) {
                                Text("查看全部")
                                Image(systemName: "chevron.right").font(AMDLTheme.iconMicro)
                            }
                        }
                        .buttonStyle(InlineTextButtonStyle())
                    }
                }
                .padding(.horizontal, 36)
            }

            if isTrackGroup(group) {
                LazyVGrid(columns: songColumns, spacing: 4) {
                    ForEach(Array(group.items.prefix(8))) { track in
                        TrackRowView(track: track, queue: group.items, showArtwork: true, store: store)
                    }
                }
                .padding(.horizontal, 36)
            } else if isFeaturedHero {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(group.items) { item in
                            FeaturedHeroCardView(item: item, store: store)
                        }
                    }
                    .padding(.horizontal, 36)
                }
                .nativeSoftHorizontalEdgeBlur()
            } else {
                BrowseCarouselView(items: group.items, store: store)
            }
        }
    }
}

private struct FeaturedHeroCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: BrowseResource
    let store: AppStore
    @ViewState private var isHovered: Bool = false

    var body: some View {
        Button {
            openBrowseItem(item, store: store)
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(width: 360, height: 214)
                    .overlay {
                        RemoteArtworkView(
                            url: item.artworkURL(size: 720),
                            cornerRadius: 16,
                            placeholderSymbol: "music.note",
                            enableHoverZoom: false,
                            maxPixelSize: 720
                        )
                        .frame(width: 360, height: 360)
                    }
                    .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.0), Color.black.opacity(0.28), Color.black.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.genres?.first?.uppercased() ?? "精选推荐")
                            .font(AMDLTheme.fontMicro)
                            .foregroundStyle(Color.white.opacity(0.82))
                            .lineLimit(1)
                        Text(item.title)
                            .font(AMDLTheme.fontTitle3)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        if !item.artist.isEmpty {
                            Text(item.artist)
                                .font(AMDLTheme.fontFootnote)
                                .foregroundStyle(Color.white.opacity(0.82))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if isHovered {
                        Image(systemName: "play.fill")
                            .font(AMDLTheme.iconSmall)
                            .foregroundStyle(Color.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.white.opacity(0.24)))
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .padding(18)
            }
            .frame(width: 360, height: 214)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AMDLTheme.hairline(for: colorScheme), lineWidth: 0.75)
            )
        }
        .buttonStyle(SubtleCardButtonStyle(cornerRadius: 16))
        .onHover { hovering in
            withAnimation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion)) { isHovered = hovering }
        }
    }
}

private struct BrowseCarouselView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let items: [BrowseResource]
    let store: AppStore
    @ViewState private var scrollIndex: Int = 0
    @ViewState private var isHovered: Bool = false

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            BrowseCoverCardView(item: item, store: store).id(idx)
                        }
                    }
                    .padding(.horizontal, 36)
                }
                .nativeSoftHorizontalEdgeBlur()

                if isHovered && items.count > 4 {
                    HStack {
                        carouselArrow("chevron.left", disabled: scrollIndex == 0) {
                            scrollIndex = max(0, scrollIndex - 3)
                            withAnimation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion)) { proxy.scrollTo(scrollIndex, anchor: .leading) }
                        }
                        Spacer()
                        carouselArrow("chevron.right", disabled: scrollIndex >= items.count - 1) {
                            scrollIndex = min(max(0, items.count - 1), scrollIndex + 3)
                            withAnimation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion)) { proxy.scrollTo(scrollIndex, anchor: .leading) }
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
            .onHover { isHovered = $0 }
        }
    }

    private func carouselArrow(_ symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(AMDLTheme.iconSmall)
        }
        .buttonStyle(GhostIconButtonStyle(size: 34, filledBackground: true))
        .disabled(disabled)
    }
}

struct BrowseCoverCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: BrowseResource
    let store: AppStore
    var cardWidth: CGFloat? = 214
    var enableHoverZoom: Bool = false
    @ViewState private var isHovered: Bool = false

    var body: some View {
        let isArtist = item.type.lowercased() == "artists" || item.type.lowercased() == "artist"
        let cornerRadius: CGFloat = isArtist ? 999 : 14

        Button {
            openBrowseItem(item, store: store)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    RemoteArtworkView(
                        url: item.artworkURL(size: 500),
                        cornerRadius: cornerRadius,
                        placeholderSymbol: isArtist ? "person.fill" : "music.note",
                        enableHoverZoom: enableHoverZoom,
                        maxPixelSize: 500
                    )

                    if isHovered && !isArtist {
                        Image(systemName: "play.fill")
                            .font(AMDLTheme.iconSmall)
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.black.opacity(0.62)))
                            .padding(10)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(AMDLTheme.fontBodySemibold)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !item.artist.isEmpty {
                        Text(item.artist)
                            .font(AMDLTheme.fontFootnote)
                            .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                            .lineLimit(1)
                    }
                }
            }
            .padding(6)
            .frame(width: cardWidth, alignment: .leading)
        }
        .buttonStyle(SubtleCardButtonStyle(cornerRadius: AMDLTheme.radiusCard))
        .onHover { hovering in
            withAnimation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion)) { isHovered = hovering }
        }
        .contextMenu {
            let isSong = item.type.lowercased() == "songs" || item.type.lowercased() == "tracks"
            Button(isSong ? "立即播放" : "查看详情") { openBrowseItem(item, store: store) }
            if isSong {
                Button("下一首播放") {
                    store.player.playNext(item, region: store.catalog.region, client: store.client)
                    store.toast.show("已设为下一首播放", style: .info)
                }
                Button("加入待播队列") {
                    store.player.appendToQueue(item, region: store.catalog.region, client: store.client)
                    store.toast.show("已加入待播队列", style: .info)
                }
            }
            if (item.downloadable && !item.url.isEmpty) || !item.url.isEmpty { Divider() }
            if item.downloadable && !item.url.isEmpty {
                Button("下载") { Task { await store.downloads.enqueue(urls: [item.url], titles: [item.title]) } }
            }
            if !item.url.isEmpty {
                Button("拷贝链接") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.url, forType: .string)
                    store.toast.show("已复制链接", style: .success)
                }
            }
        }
    }
}

@MainActor
private func openBrowseItem(_ item: BrowseResource, store: AppStore) {
    Task {
        let type = item.type.lowercased()
        if type == "library-playlists" || type == "library-playlist" {
            await store.catalog.pushRoute(.libraryDetail(id: item.id, title: item.title))
        } else if type == "songs" || type == "tracks" {
            store.player.play(track: item, region: store.catalog.region, client: store.client)
        } else {
            await store.catalog.pushRoute(.detail(type: item.type, id: item.id, title: item.title))
        }
    }
}
