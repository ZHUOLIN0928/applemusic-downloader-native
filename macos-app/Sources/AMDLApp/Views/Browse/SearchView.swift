import AMDLCore
import SwiftUI

private enum SearchScopeOption: String, CaseIterable, Hashable {
    case all = "all"
    case songs = "songs"
    case albums = "albums"
    case artists = "artists"
    case playlists = "playlists"

    var label: String {
        switch self {
        case .all: return "全部"
        case .songs: return "歌曲"
        case .albums: return "专辑"
        case .artists: return "艺人"
        case .playlists: return "歌单"
        }
    }
}

public struct SearchView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: AppStore
    @FocusState private var isSearchFocused: Bool

    public init(store: AppStore) {
        self.store = store
    }

    private var selectedScope: SearchScopeOption {
        SearchScopeOption(rawValue: store.catalog.searchScope) ?? .songs
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 204, maximum: 236), spacing: 22)
    ]

    public var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 26) {
                Text("搜索")
                    .font(AMDLTheme.fontDisplay)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))

                searchBar

                LiquidGlassSegmentedControl(
                    options: SearchScopeOption.allCases,
                    selected: selectedScope,
                    height: 34,
                    label: \.label
                ) { option in
                    withAnimation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion)) {
                        store.catalog.searchScope = option.rawValue
                    }
                    if !store.catalog.searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Task { await store.catalog.performSearch(offset: 0) }
                    }
                }

                resultsContent
                    .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: store.catalog.searchScope)
                    .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: store.catalog.searchResults?.groups.count ?? 0)
            }
            .padding(.horizontal, 36)
            .padding(.top, 94)
            .padding(.bottom, 128)
        }
        .nativeSoftVerticalEdgeBlur()
        .forceOverlayScrollbars(topInset: 72)
        .onAppear {
            isSearchFocused = true
        }
    }

    private var searchBar: some View {
        @Bindable var catalog = store.catalog
        return HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(AMDLTheme.iconMedium)
                .foregroundStyle(isSearchFocused ? AMDLTheme.accent(for: colorScheme) : AMDLTheme.secondaryText(for: colorScheme))

            TextField("歌曲、专辑、艺人或歌单", text: $catalog.searchTerm)
                .textFieldStyle(.plain)
                .font(AMDLTheme.fontBody)
                .focused($isSearchFocused)
                .onSubmit {
                    Task { await store.catalog.performSearch(offset: 0) }
                }

            if !store.catalog.searchTerm.isEmpty {
                Button {
                    store.catalog.searchTerm = ""
                    store.catalog.searchResults = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(AMDLTheme.iconRegular)
                        .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                }
                .buttonStyle(GhostIconButtonStyle(size: 26))
                .help("清除")
                .accessibilityLabel("清除搜索")
            }

            Button("搜索") {
                Task { await store.catalog.performSearch(offset: 0) }
            }
            .buttonStyle(QuietSecondaryButtonStyle())
            .disabled(store.catalog.searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .amdlFieldChrome(isFocused: isSearchFocused, cornerRadius: 14)
    }

    @ViewBuilder
    private var resultsContent: some View {
        if store.catalog.isLoading && store.catalog.searchResults == nil {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在搜索...")
                    .font(AMDLTheme.fontFootnote)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        } else if let error = store.catalog.errorMessage, store.catalog.searchResults == nil {
            AMDLEmptyStateView(
                symbol: "exclamationmark.triangle",
                title: error,
                actionTitle: "重试"
            ) {
                Task { await store.catalog.performSearch(offset: 0) }
            }
            .frame(minHeight: 220)
        } else if let response = store.catalog.searchResults {
            let hasBest = !(response.bestResults ?? []).isEmpty
            let hasGroups = response.groups.contains { !$0.items.isEmpty }

            if !hasBest && !hasGroups {
                AMDLEmptyStateView(symbol: "magnifyingglass", title: "未找到相关结果")
                    .frame(minHeight: 220)
            } else {
                VStack(alignment: .leading, spacing: 30) {
                    if let best = response.bestResults, !best.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("最佳结果")
                                .font(AMDLTheme.fontTitle3)
                                .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))

                            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 22) {
                                ForEach(best) { item in
                                    BrowseCoverCardView(item: item, store: store, cardWidth: nil)
                                }
                            }
                        }
                    }

                    ForEach(response.groups) { group in
                        if !group.items.isEmpty {
                            searchGroupView(group)
                        }
                    }

                    if let nextOffset = response.nextOffset {
                        HStack {
                            Spacer()
                            Button("加载更多") {
                                Task { await store.catalog.performSearch(offset: nextOffset) }
                            }
                            .buttonStyle(QuietSecondaryButtonStyle())
                            Spacer()
                        }
                        .padding(.top, 8)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 24) {
                if store.catalog.searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !store.catalog.recentSearches.isEmpty {
                    recentSearchesSection
                }
                AMDLEmptyStateView(symbol: "magnifyingglass", title: "输入关键词开始搜索")
                    .frame(minHeight: 200)
            }
        }
    }

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("最近搜索")
                    .font(AMDLTheme.fontTitle3)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                Spacer()
                Button("清空历史") {
                    withAnimation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion)) {
                        store.catalog.clearRecentSearches()
                    }
                }
                .buttonStyle(InlineTextButtonStyle())
            }

            SearchHistoryFlowLayout(spacing: 8, rowSpacing: 8) {
                ForEach(store.catalog.recentSearches, id: \.self) { term in
                    HStack(spacing: 4) {
                        Button {
                            store.catalog.searchTerm = term
                            Task { await store.catalog.performSearch(offset: 0) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock")
                                    .font(AMDLTheme.iconMicro)
                                    .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                                Text(term)
                                    .font(AMDLTheme.fontFootnote)
                                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                                    .lineLimit(1)
                            }
                            .padding(.leading, 10)
                            .padding(.trailing, 4)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(SubtleCardButtonStyle(cornerRadius: 999))

                        Button {
                            withAnimation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion)) {
                                store.catalog.removeRecentSearch(term)
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(AMDLTheme.iconMicro)
                                .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                        }
                        .buttonStyle(GhostIconButtonStyle(size: 20))
                        .padding(.trailing, 5)
                        .help("移除此记录")
                        .accessibilityLabel("移除搜索记录 \(term)")
                    }
                    .background(
                        Capsule(style: .continuous)
                            .fill(AMDLTheme.elevatedSurface(for: colorScheme))
                    )
                    .contextMenu {
                        Button("移除此记录") { store.catalog.removeRecentSearch(term) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func searchGroupView(_ group: BrowseGroup) -> some View {
        let isSongGroup = group.type.lowercased() == "songs" || group.type.lowercased() == "tracks"
        VStack(alignment: .leading, spacing: 12) {
            if let title = group.title, !title.isEmpty {
                Text(title)
                    .font(AMDLTheme.fontTitle3)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
            }

            if isSongGroup {
                LazyVStack(spacing: 4) {
                    ForEach(group.items) { track in
                        TrackRowView(
                            track: track,
                            queue: group.items,
                            showArtwork: true,
                            showAlbum: true,
                            store: store
                        )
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
}

private struct SearchHistoryFlowLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + rowSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + rowSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
