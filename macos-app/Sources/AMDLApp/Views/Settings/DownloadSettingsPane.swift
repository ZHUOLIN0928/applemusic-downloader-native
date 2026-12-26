import AMDLCore
import SwiftUI

struct DownloadSettingsPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var downloads: DownloadsStore
    @ViewState private var showRegionOverrides: Bool = false

    private let songTokens = ["{SongNumer}", "{SongName}", "{artist}", "{album}", "{DiscNumber}", "{year}", "{Codec}"]
    private let folderTokens = ["{artist}", "{album}", "{year}", "{id}", "{codec}"]

    var body: some View {
        Form {
            Section("位置与音质") {
                LabeledContent("下载位置") {
                    HStack(spacing: 8) {
                        Text(downloads.downloadDirectory.isEmpty ? "默认音乐目录" : downloads.downloadDirectory)
                            .font(AMDLTheme.fontCaption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("选择文件夹") {
                            Task { await downloads.chooseDownloadDirectory() }
                        }
                        .buttonStyle(QuietSecondaryButtonStyle())
                    }
                }

                Picker("默认音质", selection: $downloads.selectedQuality) {
                    Text("ALAC 无损").tag("alac")
                    Text("FLAC 无损").tag("flac")
                    Text("MP3 320 kbps").tag("mp3")
                    Text("AAC-LC").tag("aac-lc")
                    Text("Dolby Atmos").tag("atmos")
                }

                Picker("ALAC 采样率上限", selection: $downloads.preferences.alacMax) {
                    Text("48 kHz (48000)").tag(48000)
                    Text("96 kHz (96000)").tag(96000)
                    Text("192 kHz (192000)").tag(192000)
                }

                Picker("已有文件策略", selection: $downloads.existingPolicy) {
                    Text("跳过").tag("skip")
                    Text("覆盖").tag("overwrite")
                    Text("报告冲突").tag("fail")
                }

                Stepper("并行下载数：\(downloads.concurrency)", value: $downloads.concurrency, in: 1...8)
            }

            Section("元数据、歌词与封面") {
                Toggle("保存歌词文件", isOn: $downloads.preferences.saveLyrics)
                Toggle("内嵌歌词", isOn: $downloads.preferences.embedLyrics)

                VStack(alignment: .leading, spacing: 6) {
                    Picker("歌词类型", selection: $downloads.preferences.lyricsType) {
                        Text("逐字歌词 (syllable-lyrics)").tag("syllable-lyrics")
                        Text("逐行歌词 (lyrics)").tag("lyrics")
                    }
                    Text("若计划导入 Apple Music 走云端匹配官方滚动歌词，建议关闭「内嵌歌词」，避免静态自定歌词覆盖动态歌词。")
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }

                Picker("歌词格式", selection: $downloads.preferences.lyricsFormat) {
                    Text("LRC").tag("lrc")
                    Text("TTML").tag("ttml")
                }

                Toggle("内嵌封面", isOn: $downloads.preferences.embedCover)

                Picker("封面分辨率", selection: $downloads.preferences.coverSize) {
                    Text("1000×1000").tag("1000x1000")
                    Text("2000×2000").tag("2000x2000")
                    Text("3000×3000").tag("3000x3000")
                    Text("5000×5000").tag("5000x5000")
                }

                Picker("封面格式", selection: $downloads.preferences.coverFormat) {
                    Text("JPG").tag("jpg")
                    Text("PNG").tag("png")
                    Text("原图").tag("original")
                }

                Toggle("保存艺人封面", isOn: $downloads.preferences.saveArtistCover)
                Toggle("保存动态封面", isOn: $downloads.preferences.saveAnimatedArtwork)
                Toggle("歌单保留原专辑曲目信息", isOn: $downloads.preferences.useSongInfoForPlaylist)
            }

            Section {
                DisclosureGroup("跨区与语言覆盖（高级）", isExpanded: $showRegionOverrides) {
                    Picker("元数据区服", selection: $downloads.preferences.metadataRegion) {
                        Text("跟随账号默认").tag("")
                        ForEach(CatalogStore.supportedRegions, id: \.self) { region in
                            Text(AMDLTheme.regionDisplayName(for: region)).tag(region)
                        }
                    }

                    Picker("歌词区服", selection: $downloads.preferences.lyricsRegion) {
                        Text("跟随账号默认").tag("")
                        ForEach(CatalogStore.supportedRegions, id: \.self) { region in
                            Text(AMDLTheme.regionDisplayName(for: region)).tag(region)
                        }
                    }

                    Picker("语言标签", selection: $downloads.preferences.language) {
                        Text("跟随默认").tag("")
                        Text("简体中文 (zh-CN)").tag("zh-CN")
                        Text("繁体中文 (zh-TW)").tag("zh-TW")
                        Text("English (en-US)").tag("en-US")
                        Text("日本語 (ja-JP)").tag("ja-JP")
                    }
                }
            }

            Section("文件命名模板") {
                TextField("单曲文件名模板", text: $downloads.preferences.songFileFormat)
                    .font(AMDLTheme.fontMono)
                tokenRow(tokens: songTokens) { token in
                    downloads.preferences.songFileFormat.append(token)
                }

                TextField("文件夹命名模板", text: Binding(
                    get: { downloads.preferences.folderFormat ?? "" },
                    set: { downloads.preferences.folderFormat = $0 }
                ))
                .font(AMDLTheme.fontMono)
                tokenRow(tokens: folderTokens) { token in
                    let current = downloads.preferences.folderFormat ?? ""
                    downloads.preferences.folderFormat = current + token
                }
            }

            Section {
                HStack(spacing: 10) {
                    Button("保存设置") {
                        Task { await downloads.saveSettings() }
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(downloads.isSavingSettings)

                    Button("恢复默认") {
                        Task { await downloads.resetSettings() }
                    }
                    .buttonStyle(QuietSecondaryButtonStyle())
                    .disabled(downloads.isSavingSettings)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func tokenRow(tokens: [String], onTap: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tokens, id: \.self) { token in
                    Button(token) { onTap(token) }
                        .buttonStyle(InlineTextButtonStyle())
                }
            }
        }
    }
}
