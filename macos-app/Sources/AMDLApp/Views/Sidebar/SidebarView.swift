import AMDLCore
import SwiftUI

private enum SidebarSelection: Hashable {
    case home
    case discover
    case search
    case library
    case downloads
    case playlist(id: String, title: String)
}

public struct SidebarView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openSettings) private var openSettings
    @Bindable var store: AppStore
    @ViewState private var playlistsExpanded: Bool = true

    public init(store: AppStore) {
        self.store = store
    }

    private var currentSelection: SidebarSelection {
        if case .libraryDetail(let id, let title) = store.catalog.currentRoute {
            return .playlist(id: id, title: title)
        }
        switch store.catalog.selectedSection {
        case .home: return .home
        case .discover: return .discover
        case .search: return .search
        case .library: return .library
        case .downloads: return .downloads
        }
    }

    private var selectionBinding: Binding<SidebarSelection?> {
        Binding(
            get: { currentSelection },
            set: { newValue in
                guard let newValue else { return }
                switch newValue {
                case .home:
                    store.catalog.selectSection(.home)
                case .discover:
                    store.catalog.selectSection(.discover)
                case .search:
                    store.catalog.selectSection(.search)
                case .library:
                    store.catalog.selectSection(.library)
                case .downloads:
                    store.catalog.selectSection(.downloads)
                case .playlist(let id, let title):
                    Task {
                        store.catalog.selectedSection = .library
                        await store.catalog.pushRoute(.libraryDetail(id: id, title: title))
                    }
                }
            }
        )
    }

    private var libraryPlaylistItems: [BrowseResource] {
        guard let response = store.catalog.libraryPlaylists else { return [] }
        return response.groups.flatMap(\.items)
    }

    public var body: some View {
        let selected = currentSelection
        List(selection: selectionBinding) {
            Section {
                sidebarRow("主页", symbol: "house", isSelected: selected == .home)
                    .tag(SidebarSelection.home)

                sidebarRow("新发现", symbol: "square.grid.2x2", isSelected: selected == .discover)
                    .tag(SidebarSelection.discover)

                sidebarRow("搜索", symbol: "magnifyingglass", isSelected: selected == .search)
                    .tag(SidebarSelection.search)
            } header: {
                Text("浏览")
                    .font(AMDLTheme.fontCaptionSemibold)
                    .padding(.top, 38)
            }

            Section("资料库") {
                sidebarRow("我的歌单", symbol: "music.note.list", isSelected: selected == .library)
                    .tag(SidebarSelection.library)
            }

            if store.auth.snapshot.isAuthenticated && !libraryPlaylistItems.isEmpty {
                Section(isExpanded: $playlistsExpanded) {
                    ForEach(libraryPlaylistItems) { item in
                        let rowTag = SidebarSelection.playlist(id: item.id, title: item.title)
                        let isPlaylistActive = selected == rowTag || store.catalog.activeDetail?.resource?.id == item.id
                        sidebarRow(item.title, symbol: "music.note.list", isSelected: isPlaylistActive)
                            .tag(rowTag)
                    }
                } header: {
                    Text("歌单")
                        .font(AMDLTheme.fontCaptionSemibold)
                }
            }

            Section("下载") {
                HStack(spacing: 8) {
                    sidebarRow("下载任务", symbol: "arrow.down.circle", isSelected: selected == .downloads)
                    Spacer(minLength: 4)
                    SidebarActiveDownloadsBadge(downloads: store.downloads)
                }
                .tag(SidebarSelection.downloads)
            }

            Section("账户与偏好") {
                Button {
                    if store.auth.snapshot.isAuthenticated {
                        openSettings()
                        NSApp.activate(ignoringOtherApps: true)
                    } else {
                        store.auth.showLoginSheet = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(accountStatusColor)
                            .frame(width: 8, height: 8)
                        Text(accountStatusLabel)
                            .font(AMDLTheme.fontSidebarItem)
                            .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(SubtleCardButtonStyle(cornerRadius: 6, fillWhenIdle: false))

                Button {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    sidebarRow("设置", symbol: "gearshape", isSelected: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(SubtleCardButtonStyle(cornerRadius: 6, fillWhenIdle: false))
                .help("打开应用设置 (⌘,)")
            }
        }
        .listStyle(.sidebar)
        .nativeSoftVerticalEdgeBlur()
        .forceOverlayScrollbars(topInset: 48)
        .task(id: store.auth.snapshot.isAuthenticated) {
            if store.auth.snapshot.isAuthenticated {
                await store.catalog.loadSidebarLibraryIfNeeded()
            }
        }
    }

    private func sidebarRow(_ title: String, symbol: String, isSelected: Bool = false) -> some View {
        Label {
            Text(title)
                .font(AMDLTheme.fontSidebarItem)
                .fontWeight(isSelected ? .semibold : .regular)
                .lineLimit(1)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(AMDLTheme.accent(for: colorScheme))
        }
        .padding(.vertical, 4)
    }

    private var accountStatusColor: Color {
        if store.auth.snapshot.isAuthenticated {
            return AMDLTheme.success(for: colorScheme)
        }
        if store.auth.snapshot.needsTwoFactor || store.auth.snapshot.needsInteraction {
            return AMDLTheme.warning(for: colorScheme)
        }
        return AMDLTheme.tertiaryText(for: colorScheme)
    }

    private var accountStatusLabel: String {
        if store.auth.snapshot.isAuthenticated {
            if let region = store.auth.snapshot.region, !region.isEmpty {
                return "已登录 · \(region.uppercased())"
            }
            return "已登录"
        }
        if store.auth.snapshot.needsTwoFactor {
            return "等待验证"
        }
        if store.auth.snapshot.needsInteraction {
            return "需要处理"
        }
        return "登录 Apple 账户"
    }
}

/// 独立叶子节点：仅订阅 downloads.activeCount，避免下载进度轮询触发整栏重绘
private struct SidebarActiveDownloadsBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var downloads: DownloadsStore

    var body: some View {
        let count = downloads.activeCount
        Group {
            if count > 0 {
                Text("\(count)")
                    .font(AMDLTheme.fontMicro)
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(AMDLTheme.accent(for: colorScheme))
                    )
                    .numericRollTransition()
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: count > 0)
    }
}
