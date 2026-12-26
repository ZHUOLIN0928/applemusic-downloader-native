import AMDLCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case general = "外观与通用"
    case account = "账号与服务"
    case download = "下载与命名"
    case playback = "显示与播放"
    case cache = "缓存管理"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: "paintbrush"
        case .account: "person.crop.circle"
        case .download: "arrow.down.circle"
        case .playback: "play.rectangle"
        case .cache: "internaldrive"
        }
    }
}

public struct SettingsWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: AppStore
    @ViewState private var selectedCategory: SettingsCategory = .general
    @ViewState private var cacheInfo: ArtworkCacheInfo = ArtworkCacheInfo(fileCount: 0, bytesUsed: 0, limitBytes: 256 * 1024 * 1024)
    @ViewState private var cacheLimitMB: Double = 256
    @ViewState private var updateStatus: String?
    @ViewState private var latestReleaseURL: URL?
    @ViewState private var settingsFeedback: String?
    @ViewState private var settingsFeedbackIsError: Bool = false

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selectedCategory) { category in
                Label(category.rawValue, systemImage: category.symbol)
                    .font(AMDLTheme.fontSidebarItem)
                    .tag(category)
            }
            .listStyle(.sidebar)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 208, ideal: 220, max: 244)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(selectedCategory.rawValue)
                        .font(AMDLTheme.fontTitle2)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))

                    if let settingsFeedback {
                        InlineFeedbackBanner(
                            message: settingsFeedback,
                            isError: settingsFeedbackIsError,
                            onDismiss: { self.settingsFeedback = nil }
                        )
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 10)
                .frame(maxWidth: 680, alignment: .leading)

                Group {
                    switch selectedCategory {
                    case .general: generalPane
                    case .account: accountPane
                    case .download: DownloadSettingsPane(downloads: store.downloads)
                    case .playback: playbackPane
                    case .cache: cachePane
                    }
                }
                .frame(maxWidth: 680, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 820, minHeight: 580)
        .onChange(of: selectedCategory) { _, _ in
            settingsFeedback = nil
        }
        .task {
            await refreshCacheInfo()
        }
    }

    private var generalPane: some View {
        Form {
            Section("版本") {
                LabeledContent("当前版本") {
                    Text(store.serviceVersion ?? "未知")
                        .font(AMDLTheme.fontMono)
                }
                HStack(spacing: 10) {
                    Button("检查更新") {
                        Task { await checkForUpdates() }
                    }
                    .buttonStyle(QuietSecondaryButtonStyle())

                    if let releaseURL = latestReleaseURL {
                        Link("打开 GitHub 发布页", destination: releaseURL)
                            .font(AMDLTheme.fontFootnoteMedium)
                    }
                }
                if let updateStatus {
                    Text(updateStatus)
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }
            }

            Section("外观与地区") {
                Picker("外观模式", selection: $store.appearanceMode) {
                    Text("跟随系统").tag(AppearanceMode.system)
                    Text("浅色").tag(AppearanceMode.light)
                    Text("深色").tag(AppearanceMode.dark)
                }
                .pickerStyle(.segmented)

                Picker("浏览地区", selection: Binding(
                    get: { store.catalog.region },
                    set: { newRegion in Task { await store.catalog.setRegion(newRegion) } }
                )) {
                    ForEach(CatalogStore.supportedRegions, id: \.self) { region in
                        Text(AMDLTheme.regionDisplayName(for: region)).tag(region)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var accountPane: some View {
        Form {
            Section("Apple 账户") {
                LabeledContent("状态") {
                    Text(store.auth.snapshot.isAuthenticated ? "已登录" : (store.auth.snapshot.needsTwoFactor ? "等待验证" : "未登录"))
                }
                if let region = store.auth.snapshot.region, !region.isEmpty {
                    LabeledContent("地区") {
                        Text(region.uppercased())
                    }
                }
                HStack(spacing: 10) {
                    if store.auth.snapshot.isAuthenticated {
                        Button("重新验证") {
                            Task { await store.auth.recheck() }
                        }
                        .buttonStyle(QuietSecondaryButtonStyle())

                        Button("退出登录") {
                            Task { await store.auth.signOut() }
                        }
                        .buttonStyle(DestructiveSecondaryButtonStyle())
                    } else {
                        Button("登录") {
                            store.auth.showLoginSheet = true
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                    }
                }
            }

            Section("运行环境") {
                LabeledContent("运行时") { Text("macOS 原生服务") }
                LabeledContent("加速器") { Text(store.runtimeState.accelerator ?? "未知").font(AMDLTheme.fontMono) }
                LabeledContent("架构") { Text(store.runtimeState.guestMachine ?? "aarch64").font(AMDLTheme.fontMono) }
                Button("导出诊断日志") { exportDiagnostics() }
                    .buttonStyle(QuietSecondaryButtonStyle())
            }
        }
        .formStyle(.grouped)
    }

    private var playbackPane: some View {
        @Bindable var downloads = store.downloads
        return Form {
            Section("显示") {
                Toggle("自动播放动态封面", isOn: $store.autoMotionCover)
            }
            Section("歌词") {
                Picker("歌词类型", selection: $downloads.preferences.lyricsType) {
                    Text("标准歌词").tag("lyrics")
                    Text("音节同步").tag("syllable-lyrics")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var cachePane: some View {
        Form {
            Section("封面缓存") {
                LabeledContent("当前占用") {
                    Text(ByteCountFormatter.string(fromByteCount: cacheInfo.bytesUsed, countStyle: .file))
                        .monospacedDigit()
                }
                LabeledContent("条目数") {
                    Text("\(cacheInfo.fileCount)")
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("缓存上限：\(Int(cacheLimitMB)) MB")
                        .font(AMDLTheme.fontFootnote)
                    Slider(value: $cacheLimitMB, in: 64...1024, step: 64) { _ in
                        Task {
                            await store.artworkCache.setLimitMB(Int(cacheLimitMB))
                            await refreshCacheInfo()
                        }
                    }
                }
                Button("清理缓存") {
                    Task {
                        await store.artworkCache.clear()
                        await refreshCacheInfo()
                        settingsFeedbackIsError = false
                        settingsFeedback = "缓存已清理"
                    }
                }
                .buttonStyle(DestructiveSecondaryButtonStyle())
            }
        }
        .formStyle(.grouped)
    }

    private func refreshCacheInfo() async {
        let info = await store.artworkCache.info()
        cacheInfo = info
        cacheLimitMB = Double(max(64, info.limitBytes / (1024 * 1024)))
    }

    private func checkForUpdates() async {
        let current = store.serviceVersion ?? "0.0.0"
        do {
            if let info = try await store.updateChecker.check(currentVersion: current, force: true) {
                latestReleaseURL = info.releaseURL
                updateStatus = info.isUpdateAvailable
                    ? "发现新版本：\(info.latestVersion)"
                    : "当前已是最新版本（\(info.currentVersion)）"
            } else {
                updateStatus = "暂未获取到版本信息"
            }
        } catch {
            updateStatus = "检查更新失败：\(error.localizedDescription)"
        }
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "amdl-diagnostics.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    try await store.exportDiagnostics(to: url)
                    settingsFeedbackIsError = false
                    settingsFeedback = "诊断日志已导出"
                } catch {
                    settingsFeedbackIsError = true
                    settingsFeedback = "导出诊断日志失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
