import AMDLCore
import AppKit
import SwiftUI

public struct MainShellView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: AppStore

    @ViewState private var columnVisibility: NavigationSplitViewVisibility = .all
    @ViewState private var leadingControlsInset: CGFloat = 0
    @ViewState private var isFullScreen: Bool = false
    @ViewState private var toastTriggerId: Int = 0
    @ViewState private var refreshRotation: Double = 0

    private static let regionOptions: [LiquidGlassMenuOption<String>] =
        CatalogStore.supportedRegions.map {
            LiquidGlassMenuOption(title: AMDLTheme.regionDisplayName(for: $0), value: $0)
        }

    public init(store: AppStore) {
        self.store = store
    }

    private var showRuntimeGate: Bool {
        store.isBooting
            || store.serviceError != nil
            || store.runtimeState.isFailed
            || store.auth.snapshot.state == "runtime_unavailable"
    }

    private var regionBinding: Binding<String> {
        Binding(
            get: { store.catalog.region },
            set: { next in Task { await store.catalog.setRegion(next) } }
        )
    }

    private var activePageID: String {
        if showRuntimeGate { return "runtime-gate" }
        if let route = store.catalog.currentRoute {
            return "route-\(route)"
        }
        return "section-\(store.catalog.selectedSection)"
    }

    public var body: some View {
        ZStack {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                SidebarView(store: store)
                    .navigationSplitViewColumnWidth(min: 236, ideal: 256, max: 296)
            } detail: {
                ZStack(alignment: .top) {
                    AMDLTheme.canvas(for: colorScheme)
                        .ignoresSafeArea()

                    detailContent
                        .id(activePageID)
                        .transition(.opacity)
                        .animation(
                            AMDLTheme.motion(AMDLTheme.springPage, reduceMotion: reduceMotion),
                            value: activePageID
                        )

                    if !showRuntimeGate {
                        ProgressiveTopEdgeBlur(height: 98)
                            .allowsHitTesting(false)
                            .ignoresSafeArea(.container, edges: .top)

                        floatingTopBar
                            .ignoresSafeArea(.container, edges: .top)
                    }
                }
                .overlay(alignment: .bottom) {
                    if store.player.currentTrack != nil && !store.player.isExpandedNowPlaying {
                        MiniPlayerBarView(store: store)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .move(edge: .bottom).combined(with: .opacity)
                            )
                    }
                }
                .overlay(alignment: .bottom) {
                    toastOverlay
                }
            }
            .navigationSplitViewStyle(.balanced)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .background(SeamlessTitlebarConfigurator())
            .background(
                WindowLeadingControlsSafeInsetReader(
                    isSidebarHidden: columnVisibility == .detailOnly
                ) { inset in
                    leadingControlsInset = inset
                }
            )
            .background(
                WindowToolbarVisibilityController(
                    isHidden: store.player.isExpandedNowPlaying,
                    onFullScreenChange: { full in isFullScreen = full }
                )
            )

            if store.player.isExpandedNowPlaying {
                NowPlayingOverlayView(store: store)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.985))
                    )
                    .zIndex(90)
            }
        }
        .tint(AMDLTheme.accent(for: colorScheme))
        .animation(AMDLTheme.motion(AMDLTheme.springPage, reduceMotion: reduceMotion), value: store.player.isExpandedNowPlaying)
        .animation(AMDLTheme.motion(AMDLTheme.springEmerge, reduceMotion: reduceMotion), value: store.player.currentTrack != nil)
        .sheet(isPresented: Binding(
            get: { store.auth.showLoginSheet },
            set: { store.auth.showLoginSheet = $0 }
        )) {
            LoginSheetView(auth: store.auth)
        }
        .onChange(of: store.toast.message) { _, newMessage in
            if newMessage != nil { toastTriggerId += 1 }
        }
        .onChange(of: store.auth.snapshot.state) { _, newState in
            if (newState == "needs_2fa" || newState == "needs_interaction") && !store.auth.showLoginSheet {
                store.auth.showLoginSheet = true
            }
        }
        .task {
            if store.client == nil && store.isBooting {
                await store.start()
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if showRuntimeGate {
            RuntimeStatusView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let route = store.catalog.currentRoute {
            DetailView(store: store, route: route)
        } else {
            switch store.catalog.selectedSection {
            case .home:
                BrowseHomeView(store: store, section: .home)
            case .discover:
                BrowseHomeView(store: store, section: .discover)
            case .library:
                BrowseHomeView(store: store, section: .library)
            case .search:
                SearchView(store: store)
            case .downloads:
                DownloadsView(store: store)
            }
        }
    }

    private var floatingTopBar: some View {
        let extraLeading: CGFloat = (columnVisibility == .detailOnly && !isFullScreen)
            ? max(leadingControlsInset + 12, 122)
            : 20

        return ZStack {
            TopBarWindowDragGuard()
                .frame(height: 68)

            HStack(spacing: 12) {
                GlassEffectContainer(spacing: 0) {
                    HStack(spacing: 0) {
                        Button {
                            Task { await store.catalog.goBack() }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(AMDLTheme.iconRegular)
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(GhostIconButtonStyle(size: 38))
                        .disabled(!store.catalog.canGoBack)
                        .help("返回上一页 (⌘[)")
                        .accessibilityLabel("返回上一页")

                        Rectangle()
                            .fill(AMDLTheme.hairline(for: colorScheme))
                            .frame(width: 1, height: 18)

                        Button {
                            Task { await store.catalog.goForward() }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(AMDLTheme.iconRegular)
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(GhostIconButtonStyle(size: 38))
                        .disabled(!store.catalog.canGoForward)
                        .help("前进 (⌘])")
                        .accessibilityLabel("前进")
                    }
                    .frame(height: 38)
                    .nativeLiquidGlassCapsule(interactive: true)
                }
                .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: extraLeading)

                Spacer(minLength: 10)

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if store.downloads.activeCount > 0 {
                            activeDownloadsPill
                                .transition(.scale(scale: 0.92).combined(with: .opacity))
                        }

                        LiquidGlassMenuPicker(
                            selection: regionBinding,
                            options: Self.regionOptions
                        )
                        .frame(height: 38)
                        .help("切换浏览地区")

                        Button {
                            withAnimation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion)) {
                                refreshRotation += 360
                            }
                            Task { await store.catalog.refreshCurrent() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(AMDLTheme.iconRegular)
                                .rotationEffect(.degrees(refreshRotation))
                        }
                        .buttonStyle(FloatingGlassControlButtonStyle(isCircle: true, size: 38))
                        .help("刷新当前目录 (⌘R)")
                        .accessibilityLabel("刷新当前目录")

                        if columnVisibility == .detailOnly && store.catalog.selectedSection != .search {
                            Button {
                                store.catalog.selectSection(.search)
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(AMDLTheme.iconRegular)
                            }
                            .buttonStyle(FloatingGlassControlButtonStyle(isCircle: true, size: 38))
                            .help("搜索音乐 (⌘K)")
                            .accessibilityLabel("搜索音乐")
                        }
                    }
                }
                .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: store.downloads.activeCount > 0)
            }
            .padding(.leading, extraLeading)
            .padding(.trailing, 22)
            .padding(.top, 14)
        }
        .frame(height: 68)
    }

    private var activeDownloadsPill: some View {
        let ringProgress = min(1.0, max(0.0, store.downloads.activeProgress))
        return Button {
            store.catalog.selectSection(.downloads)
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .stroke(AMDLTheme.hairline(for: colorScheme), lineWidth: 2.2)
                    Circle()
                        .trim(from: 0, to: max(0.08, ringProgress))
                        .stroke(
                            AMDLTheme.accent(for: colorScheme),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(
                            AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion),
                            value: ringProgress
                        )
                }
                .frame(width: 18, height: 18)

                Text("\(store.downloads.activeCount) 项下载中")
                    .font(AMDLTheme.fontCaptionSemibold)
                    .monospacedDigit()
                    .numericRollTransition()

                if store.downloads.aggregateSpeed > 0 {
                    Text(formattedSpeed(Double(store.downloads.aggregateSpeed)))
                        .font(AMDLTheme.fontMono)
                        .monospacedDigit()
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .numericRollTransition()
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
        }
        .buttonStyle(FloatingGlassControlButtonStyle(isCircle: false, size: 38))
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let message = store.toast.message {
            FloatingToastHUDView(
                message: message,
                isError: store.toast.isError,
                triggerId: toastTriggerId
            )
            .padding(.bottom, store.player.currentTrack != nil ? 112 : 28)
            .transition(
                reduceMotion
                    ? .opacity
                    : .move(edge: .bottom).combined(with: .opacity)
            )
            .zIndex(100)
            .allowsHitTesting(false)
        }
    }

    private func formattedSpeed(_ bytesPerSecond: Double) -> String {
        let mb = bytesPerSecond / (1024 * 1024)
        if mb >= 1 {
            return String(format: "%.1f MB/s", mb)
        }
        return String(format: "%.0f KB/s", bytesPerSecond / 1024)
    }
}
