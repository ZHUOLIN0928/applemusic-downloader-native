import AMDLCore
import AVKit
import SwiftUI

public struct DetailView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: AppStore
    let route: NavigationRoute
    @ViewState private var motionPlayer: AVPlayer?
    @ViewState private var motionTempURL: URL?
    @ViewState private var motionEndObserver: NSObjectProtocol?

    public init(store: AppStore, route: NavigationRoute) {
        self.store = store
        self.route = route
    }

    private var detail: BrowseResponse? { store.catalog.activeDetail }
    private var resource: BrowseResource? { detail?.resource }
    private var trackList: [BrowseResource] { detail?.tracks ?? [] }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 204, maximum: 236), spacing: 22)
    ]

    public var body: some View {
        Group {
            if store.catalog.isLoading && detail == nil {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.regular)
                    Text("正在加载...")
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.catalog.errorMessage, detail == nil {
                AMDLEmptyStateView(symbol: "exclamationmark.triangle", title: error, actionTitle: "返回") {
                    Task { await store.catalog.goBack() }
                }
            } else if let detail {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 34) {
                        if let resource {
                            heroHeader(resource)
                        } else {
                            Text(route.title)
                                .font(AMDLTheme.fontDisplay)
                                .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                        }

                        if let artistHome = detail.artistHome {
                            artistHomeSection(artistHome)
                        }

                        if !trackList.isEmpty {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(trackList.enumerated()), id: \.element.id) { idx, track in
                                    TrackRowView(
                                        track: track,
                                        queue: trackList,
                                        showArtwork: resource?.type.lowercased().contains("playlist") == true,
                                        showAlbum: resource?.type.lowercased().contains("playlist") == true,
                                        indexNumber: idx + 1,
                                        store: store
                                    )
                                }
                            }
                        }

                        ForEach(detail.groups) { group in
                            if !group.items.isEmpty {
                                detailGroupSection(group)
                            }
                        }

                        if detail.nextOffset != nil {
                            HStack {
                                Spacer()
                                Button("加载更多") { loadMore() }
                                    .buttonStyle(QuietSecondaryButtonStyle())
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.top, 94)
                    .padding(.bottom, 128)
                }
                .nativeSoftVerticalEdgeBlur()
                .forceOverlayScrollbars(topInset: 72)
            } else {
                AMDLEmptyStateView(symbol: "music.note", title: "暂无详情")
            }
        }
        .task(id: motionTaskKey) {
            await loadMotionCoverIfNeeded()
        }
        .onDisappear {
            cleanupMotionPlayer()
        }
    }

    private var motionTaskKey: String {
        "\(route.title)-\(resource?.id ?? "")-\(store.autoMotionCover)"
    }

    private func heroHeader(_ item: BrowseResource) -> some View {
        let isArtist = item.type.lowercased() == "artists" || item.type.lowercased() == "artist"
        let cornerRadius: CGFloat = isArtist ? 134 : 18

        return HStack(alignment: .bottom, spacing: 30) {
            ZStack {
                if let motionPlayer, store.autoMotionCover {
                    VideoPlayer(player: motionPlayer)
                        .disabled(true)
                        .aspectRatio(1, contentMode: .fill)
                        .frame(width: 268, height: 268)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(AMDLTheme.hairline(for: colorScheme), lineWidth: 0.75)
                        )
                } else {
                    RemoteArtworkView(
                        url: item.artworkURL(size: 720),
                        cornerRadius: cornerRadius,
                        placeholderSymbol: isArtist ? "person.fill" : "music.note",
                        maxPixelSize: 720
                    )
                    .frame(width: 268, height: 268)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(item.title)
                    .font(AMDLTheme.fontTitle1)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                    .lineLimit(2)

                if !item.artist.isEmpty {
                    if let artistId = item.artistId, !artistId.isEmpty {
                        Button(item.artist) {
                            Task {
                                await store.catalog.pushRoute(.detail(type: "artists", id: artistId, title: item.artist))
                            }
                        }
                        .buttonStyle(InlineTextButtonStyle(prominent: true))
                        .padding(.leading, -8)
                    } else {
                        Text(item.artist)
                            .font(AMDLTheme.fontHeadline)
                            .foregroundStyle(AMDLTheme.accent(for: colorScheme))
                    }
                }

                let meta = metadataLine(for: item)
                if !meta.isEmpty {
                    Text(meta)
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }

                if let desc = item.description, !desc.isEmpty {
                    Text(desc)
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .lineLimit(3)
                        .frame(maxWidth: 560, alignment: .leading)
                }

                HStack(spacing: 12) {
                    if !trackList.isEmpty {
                        Button {
                            store.player.play(
                                track: trackList[0],
                                inQueue: trackList,
                                region: store.catalog.region,
                                client: store.client
                            )
                        } label: {
                            Label("播放全部", systemImage: "play.fill")
                                .frame(height: 24)
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        .frame(height: 44)
                    }

                    if item.downloadable && !item.url.isEmpty {
                        Button {
                            Task { await store.downloads.enqueue(urls: [item.url], titles: [item.title]) }
                        } label: {
                            Label("下载全部", systemImage: "arrow.down.circle")
                                .frame(height: 24)
                        }
                        .buttonStyle(QuietSecondaryButtonStyle())
                        .frame(height: 44)
                    }
                }
                .padding(.top, 10)
            }

            Spacer(minLength: 0)
        }
    }

    private func metadataLine(for item: BrowseResource) -> String {
        var parts: [String] = []
        if let genre = item.genres?.first, !genre.isEmpty { parts.append(genre) }
        if let releaseDate = item.releaseDate, releaseDate.count >= 4 {
            parts.append(String(releaseDate.prefix(4)))
        }
        let count = item.trackCount ?? (trackList.isEmpty ? nil : trackList.count)
        if let count, count > 0 { parts.append("\(count) 首曲目") }
        return parts.joined(separator: " · ")
    }

    private func artistHomeSection(_ artistHome: ArtistHome) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            if let latest = artistHome.latestRelease {
                VStack(alignment: .leading, spacing: 12) {
                    Text("最新发布")
                        .font(AMDLTheme.fontTitle3)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                    BrowseCoverCardView(item: latest, store: store, cardWidth: 214)
                }
            }

            if let topSongs = artistHome.topSongs, !topSongs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("热门歌曲")
                        .font(AMDLTheme.fontTitle3)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                    LazyVStack(spacing: 4) {
                        ForEach(topSongs) { song in
                            TrackRowView(track: song, queue: topSongs, showArtwork: true, store: store)
                        }
                    }
                }
            }
        }
    }

    private func detailGroupSection(_ group: BrowseGroup) -> some View {
        let isSongs = group.type.lowercased() == "songs" || group.type.lowercased() == "tracks"
        return VStack(alignment: .leading, spacing: 14) {
            if let title = group.title, !title.isEmpty {
                Text(title)
                    .font(AMDLTheme.fontTitle3)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
            }

            if isSongs {
                LazyVStack(spacing: 4) {
                    ForEach(group.items) { song in
                        TrackRowView(track: song, queue: group.items, showArtwork: true, store: store)
                    }
                }
            } else {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 22) {
                    ForEach(group.items) { item in
                        BrowseCoverCardView(item: item, store: store, cardWidth: nil)
                    }
                }
            }
        }
    }

    private func loadMore() {
        guard let nextOffset = detail?.nextOffset, let client = store.client else { return }
        Task {
            let region = store.catalog.region
            let more: BrowseResponse?
            switch route {
            case .detail(let type, let id, _):
                more = try? await client.getCatalogDetail(region: region, type: type, id: id, offset: nextOffset)
            case .libraryDetail(let id, _):
                more = try? await client.getCatalogLibraryDetail(region: region, id: id, offset: nextOffset)
            case .artistAlbums(let id, _):
                more = try? await client.getCatalogArtistAlbums(region: region, id: id, offset: nextOffset)
            case .recommendation(let id, _):
                more = try? await client.getCatalogRecommendation(region: region, id: id, offset: nextOffset)
            }
            guard let more, var current = store.catalog.activeDetail else { return }
            if let extraTracks = more.tracks { current.tracks = (current.tracks ?? []) + extraTracks }
            if !more.groups.isEmpty { current.groups.append(contentsOf: more.groups) }
            current.nextOffset = more.nextOffset
            store.catalog.activeDetail = current
        }
    }

    private func loadMotionCoverIfNeeded() async {
        cleanupMotionPlayer()
        guard store.autoMotionCover, let resource, let client = store.client else { return }
        let kind = resource.type.lowercased()
        guard kind.contains("album") || kind.contains("playlist") else { return }
        let normalizedKind = kind.contains("playlist") ? "playlists" : "albums"
        guard let data = try? await client.fetchMotionCover(region: store.catalog.region, kind: normalizedKind, id: resource.id),
              !Task.isCancelled else { return }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("amdl-motion-\(resource.id).mp4")
        do {
            try await Task.detached(priority: .utility) {
                try data.write(to: tempURL, options: .atomic)
            }.value
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }
            let player = AVPlayer(url: tempURL)
            player.isMuted = true
            player.actionAtItemEnd = .none
            let observer = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak player] _ in
                player?.seek(to: .zero)
                player?.play()
            }
            self.motionEndObserver = observer
            self.motionTempURL = tempURL
            self.motionPlayer = player
            player.play()
        } catch {
            return
        }
    }

    private func cleanupMotionPlayer() {
        if let observer = motionEndObserver {
            NotificationCenter.default.removeObserver(observer)
            motionEndObserver = nil
        }
        motionPlayer?.pause()
        motionPlayer = nil
        if let tempURL = motionTempURL {
            try? FileManager.default.removeItem(at: tempURL)
            motionTempURL = nil
        }
    }
}
