import AppKit
import Foundation
import Observation

@MainActor
@Observable
public final class DownloadsStore {
    public var jobs: [Job] = [] {
        didSet {
            syncSystemActivityAndBadge()
        }
    }
    public var downloadDirectory: String = ""
    public var preferences: DownloadPreferences = .default
    public var defaultPreferences: DownloadPreferences = .default
    public var concurrency: Int = 2
    private static let selectedQualityKey = "amdl.selectedQuality"
    private static let existingPolicyKey = "amdl.existingPolicy"

    public var selectedQuality: String {
        didSet {
            defaults.set(selectedQuality, forKey: Self.selectedQualityKey)
        }
    }
    public var existingPolicy: String {
        didSet {
            defaults.set(existingPolicy, forKey: Self.existingPolicyKey)
        }
    }
    public var isAppActive: Bool = true
    public var capabilities: CapabilitiesResponse?
    public var pasteURL: String = ""
    public var isResolving: Bool = false
    public var isSavingSettings: Bool = false
    public var expandedJobIds: Set<String> = []
    public var jobItemsCache: [String: [JobItem]] = [:]

    public var activeCount: Int {
        jobs.reduce(0) { $0 + ($1.isActive ? 1 : 0) }
    }

    public var aggregateSpeed: Int64 {
        jobs.reduce(0) { $0 + ($1.isActive ? ($1.transfer?.bytesPerSecond ?? 0) : 0) }
    }

    public var activeProgress: Double {
        var sum = 0.0
        var count = 0
        for job in jobs where job.isActive {
            sum += job.progressFraction
            count += 1
        }
        guard count > 0 else { return 0 }
        return sum / Double(count)
    }

    private let defaults: UserDefaults
    private var client: (any AMDLClientProtocol)?
    private weak var toast: ToastStore?
    private var pollingTask: Task<Void, Never>?
    private var sleepActivityToken: NSObjectProtocol?

    public init(
        client: (any AMDLClientProtocol)? = nil,
        toast: ToastStore? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.toast = toast
        self.defaults = defaults
        self.selectedQuality = defaults.string(forKey: Self.selectedQualityKey) ?? "alac"
        self.existingPolicy = defaults.string(forKey: Self.existingPolicyKey) ?? "skip"
    }

    public func bind(client: any AMDLClientProtocol, toast: ToastStore? = nil) {
        self.client = client
        if let toast { self.toast = toast }
    }

    public func startPolling(interval: Duration? = nil) {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshJobs()
                let sleepDuration: Duration
                if let interval {
                    sleepDuration = interval
                } else {
                    sleepDuration = self.pollingInterval()
                }
                try? await Task.sleep(for: sleepDuration)
            }
        }
    }

    public func pollingInterval() -> Duration {
        if jobs.contains(where: \.isActive) {
            return .seconds(1)
        }
        return isAppActive ? .seconds(5) : .seconds(15)
    }

    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        clearSystemActivityAndBadge()
    }

    private func syncSystemActivityAndBadge() {
        let count = activeCount
        if count > 0 {
            if let app = NSApp {
                app.dockTile.badgeLabel = "\(count)"
            }
            if sleepActivityToken == nil {
                sleepActivityToken = ProcessInfo.processInfo.beginActivity(
                    options: [.idleSystemSleepDisabled, .automaticTerminationDisabled],
                    reason: "Apple Music 下载任务进行中"
                )
            }
        } else {
            clearSystemActivityAndBadge()
        }
    }

    private func clearSystemActivityAndBadge() {
        if let app = NSApp {
            app.dockTile.badgeLabel = nil
        }
        if let token = sleepActivityToken {
            ProcessInfo.processInfo.endActivity(token)
            sleepActivityToken = nil
        }
    }

    public func refreshJobs() async {
        guard let client else { return }
        if let resp = try? await client.listJobs(limit: 100, summary: true) {
            self.jobs = resp.jobs
        }
    }

    public func loadSettingsAndCapabilities() async {
        guard let client else { return }
        async let capsTask = try? client.getCapabilities()
        async let prefsTask = try? client.getDownloadSettings()
        async let concTask = try? client.getDownloadConcurrency()

        let (caps, prefs, conc) = await (capsTask, prefsTask, concTask)
        if let caps { self.capabilities = caps }
        if let prefs {
            self.preferences = prefs.preferences
            if let defaults = prefs.defaults {
                self.defaultPreferences = defaults
            }
        }
        if let conc {
            self.concurrency = conc.concurrency
        }
    }

    @discardableResult
    public func enqueue(urls: [String], titles: [String]? = nil) async -> Bool {
        await enqueue(urls: urls, titles: titles, customToast: nil)
    }

    @discardableResult
    private func enqueue(urls: [String], titles: [String]?, customToast: String?) async -> Bool {
        guard let client else { return false }
        let cleaned = urls.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return false }

        let request = CreateJobsRequest(
            urls: cleaned,
            titles: titles,
            quality: selectedQuality,
            existingPolicy: existingPolicy
        )
        do {
            let response = try await client.createJobs(request)
            if !response.jobs.isEmpty {
                jobs.insert(contentsOf: response.jobs, at: 0)
            } else {
                await refreshJobs()
            }
            toast?.show(customToast ?? "已加入下载队列（\(cleaned.count) 项）", style: .success)
            return true
        } catch {
            toast?.show(error.localizedDescription, style: .error)
            return false
        }
    }

    @discardableResult
    public func resolveAndEnqueue(url: String) async -> Bool {
        guard let client else { return false }
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.lowercased().contains("/library/playlist/") {
            let ok = await enqueue(urls: [trimmed])
            if ok { pasteURL = "" }
            return ok
        }
        isResolving = true
        defer { isResolving = false }
        do {
            let resolved = try await client.resolveBrowserDownload(url: trimmed)
            let ok = await enqueue(urls: [resolved.url])
            if ok { pasteURL = "" }
            return ok
        } catch {
            toast?.show(error.localizedDescription, style: .error)
            return false
        }
    }

    public func resolveAndEnqueueBatch(rawInput: String) async {
        guard let client else { return }
        var seen = Set<String>()
        var urls: [String] = []
        for token in rawInput.components(separatedBy: .whitespacesAndNewlines) {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            urls.append(trimmed)
        }
        guard !urls.isEmpty else { return }
        if urls.count == 1 {
            await resolveAndEnqueue(url: urls[0])
            return
        }
        isResolving = true
        defer { isResolving = false }
        var resolvedURLs: [String] = []
        resolvedURLs.reserveCapacity(urls.count)
        for url in urls {
            if url.lowercased().contains("/library/playlist/") {
                resolvedURLs.append(url)
                continue
            }
            if let resolved = try? await client.resolveBrowserDownload(url: url) {
                resolvedURLs.append(resolved.url)
            } else {
                resolvedURLs.append(url)
            }
        }
        let ok = await enqueue(urls: resolvedURLs, titles: nil, customToast: "已批量加入 \(resolvedURLs.count) 个下载任务")
        if ok { pasteURL = "" }
    }

    public func retryAllFailed() async {
        guard let client else { return }
        let retryableStatuses: Set<String> = ["failed", "interrupted", "partial"]
        let targets = jobs.filter { retryableStatuses.contains($0.status.lowercased()) }
        guard !targets.isEmpty else {
            toast?.show("当前没有需要重试的任务", style: .info)
            return
        }
        var succeeded = 0
        for job in targets {
            if (try? await client.retryJob(id: job.id)) != nil {
                succeeded += 1
            }
        }
        await refreshJobs()
        toast?.show("已批量重试 \(succeeded) 个任务", style: succeeded > 0 ? .success : .error)
    }

    public func importJobToAppleMusic(jobId: String) async {
        guard let client else { return }
        do {
            let loc = try await client.getJobLocation(id: jobId)
            guard let path = loc.resolvedPath else {
                toast?.show("未找到对应文件位置", style: .error)
                return
            }
            let fm = FileManager.default
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
                toast?.show("文件不存在或已被移动", style: .error)
                return
            }
            let supportedExts: Set<String> = ["m4a", "mp3", "aac", "wav", "aif", "aiff", "mp4", "mov"]
            var supportedURLs: [URL] = []
            var flacURLs: [URL] = []

            let classify: (URL) -> Void = { fileURL in
                let ext = fileURL.pathExtension.lowercased()
                if supportedExts.contains(ext) {
                    supportedURLs.append(fileURL)
                } else if ext == "flac" {
                    flacURLs.append(fileURL)
                }
            }

            if isDir.boolValue {
                let rootURL = URL(fileURLWithPath: path, isDirectory: true)
                if let enumerator = fm.enumerator(
                    at: rootURL,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    while let next = enumerator.nextObject() as? URL {
                        let isRegular = (try? next.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                        if isRegular {
                            classify(next)
                        }
                    }
                }
            } else {
                classify(URL(fileURLWithPath: path))
            }

            if supportedURLs.isEmpty && !flacURLs.isEmpty {
                toast?.show("Apple Music「音乐」App 原生不支持直接导入 FLAC，请在设置中选择 ALAC 无损格式后下载再导入。", style: .error)
                return
            }
            guard !supportedURLs.isEmpty else {
                toast?.show("未找到可导入的音频文件", style: .error)
                return
            }
            let musicAppURL = URL(fileURLWithPath: "/System/Applications/Music.app")
            try await NSWorkspace.shared.open(
                supportedURLs,
                withApplicationAt: musicAppURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
            toast?.show("已向「音乐」App 移交 \(supportedURLs.count) 个音频文件", style: .success)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func toggleExpanded(jobId: String) async {
        if expandedJobIds.contains(jobId) {
            expandedJobIds.remove(jobId)
            return
        }
        expandedJobIds.insert(jobId)
        await loadJobItems(jobId: jobId)
    }

    public func loadJobItems(jobId: String) async {
        guard let client else { return }
        if let resp = try? await client.getJobItems(id: jobId, offset: 0, limit: 100) {
            jobItemsCache[jobId] = resp.items
        }
    }

    public func cancel(jobId: String) async {
        guard let client else { return }
        do {
            try await client.cancelJob(id: jobId)
            await refreshJobs()
            toast?.show("已请求取消任务", style: .info)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func retry(jobId: String) async {
        guard let client else { return }
        do {
            try await client.retryJob(id: jobId)
            await refreshJobs()
            toast?.show("已重新加入重试队列", style: .success)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func delete(jobId: String, deleteFiles: Bool = false) async {
        guard let client else { return }
        do {
            try await client.deleteJob(id: jobId, deleteFiles: deleteFiles)
            jobs.removeAll { $0.id == jobId }
            jobItemsCache.removeValue(forKey: jobId)
            expandedJobIds.remove(jobId)
            toast?.show(deleteFiles ? "已删除记录与文件" : "已移除下载记录", style: .info)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func revealInFinder(jobId: String) async {
        guard let client else { return }
        do {
            let loc = try await client.getJobLocation(id: jobId)
            guard let path = loc.resolvedPath else {
                toast?.show("未找到对应文件位置", style: .error)
                return
            }
            let url = URL(fileURLWithPath: path)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func saveSettings() async {
        guard let client else { return }
        isSavingSettings = true
        defer { isSavingSettings = false }
        do {
            let updated = try await client.saveDownloadSettings(preferences)
            self.preferences = updated.preferences
            let updatedConc = try await client.saveDownloadConcurrency(concurrency)
            self.concurrency = updatedConc.concurrency
            toast?.show("下载设置已保存", style: .success)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func resetSettings() async {
        guard let client else { return }
        isSavingSettings = true
        defer { isSavingSettings = false }
        do {
            let updated = try await client.resetDownloadSettings()
            self.preferences = updated.preferences
            if let defaults = updated.defaults {
                self.defaultPreferences = defaults
            }
            toast?.show("已恢复默认下载设置", style: .success)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func setDownloadDirectory(_ path: String) async {
        guard let client else { return }
        do {
            let updated = try await client.setDownloadDirectory(path)
            self.downloadDirectory = updated.downloadDirectory
            toast?.show("下载目录已更新", style: .success)
        } catch {
            toast?.show(error.localizedDescription, style: .error)
        }
    }

    public func chooseDownloadDirectory() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        if panel.runModal() == .OK, let url = panel.url {
            await setDownloadDirectory(url.path)
        }
    }
}
