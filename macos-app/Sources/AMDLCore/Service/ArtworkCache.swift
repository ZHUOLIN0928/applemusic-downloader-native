import CryptoKit
import Foundation

public struct ArtworkCacheInfo: Sendable, Equatable {
    public var fileCount: Int
    public var bytesUsed: Int64
    public var limitBytes: Int64

    public init(fileCount: Int, bytesUsed: Int64, limitBytes: Int64) {
        self.fileCount = fileCount
        self.bytesUsed = bytesUsed
        self.limitBytes = limitBytes
    }
}

public actor ArtworkCache {
    public static let shared = ArtworkCache()
    public static let didClearNotification = Notification.Name("AMDLArtworkCacheDidClear")

    private let memory = NSCache<NSString, NSData>()
    private let directory: URL
    private var limitBytes: Int64
    private let session: URLSession
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var writesSincePrune: Int = 0
    private var isPruning: Bool = false
    private static let pruneInterval = 25

    public init(directory: URL? = nil, limitMB: Int = 256, session: URLSession = .shared) {
        let base = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AMDLNative/ArtworkCache", isDirectory: true)
        self.directory = base
        self.limitBytes = Int64(max(16, limitMB)) * 1024 * 1024
        self.session = session
        self.memory.totalCostLimit = 64 * 1024 * 1024
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    public func setLimitMB(_ mb: Int) {
        limitBytes = Int64(max(16, mb)) * 1024 * 1024
        schedulePrune(force: true)
    }

    public func data(for url: URL) async -> Data? {
        let key = Self.cacheKey(for: url)
        if let cached = memory.object(forKey: key as NSString) {
            return Data(referencing: cached)
        }

        let fileURL = directory.appendingPathComponent(key)
        if let diskData = try? Data(contentsOf: fileURL), !diskData.isEmpty {
            memory.setObject(diskData as NSData, forKey: key as NSString, cost: diskData.count)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
            return diskData
        }

        if let existing = inFlight[key] {
            return await existing.value
        }

        let session = self.session
        let task = Task<Data?, Never> {
            guard let (downloaded, response) = try? await session.data(from: url),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !downloaded.isEmpty,
                  downloaded.count <= 16 * 1024 * 1024 else {
                return nil
            }
            return downloaded
        }
        inFlight[key] = task
        let downloaded = await task.value
        inFlight.removeValue(forKey: key)

        guard let downloaded else { return nil }
        memory.setObject(downloaded as NSData, forKey: key as NSString, cost: downloaded.count)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? downloaded.write(to: fileURL, options: .atomic)
        writesSincePrune += 1
        if writesSincePrune >= Self.pruneInterval {
            schedulePrune(force: false)
        }
        return downloaded
    }

    public func info() -> ArtworkCacheInfo {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ArtworkCacheInfo(fileCount: 0, bytesUsed: 0, limitBytes: limitBytes)
        }
        var bytes: Int64 = 0
        for file in urls {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            bytes += Int64(size)
        }
        return ArtworkCacheInfo(fileCount: urls.count, bytesUsed: bytes, limitBytes: limitBytes)
    }

    public func clear() {
        memory.removeAllObjects()
        writesSincePrune = 0
        let fm = FileManager.default
        if let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in urls {
                try? fm.removeItem(at: file)
            }
        }
        Task { @MainActor in
            NotificationCenter.default.post(name: Self.didClearNotification, object: nil)
        }
    }

    private func schedulePrune(force: Bool) {
        if isPruning && !force { return }
        if isPruning { return }
        isPruning = true
        writesSincePrune = 0
        let dir = self.directory
        let limit = self.limitBytes
        Task.detached(priority: .utility) { [weak self] in
            Self.pruneDirectory(dir, limitBytes: limit)
            await self?.finishPruning()
        }
    }

    private func finishPruning() {
        isPruning = false
    }

    private nonisolated static func pruneDirectory(_ directory: URL, limitBytes: Int64) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var entries: [(url: URL, size: Int64, modified: Date)] = []
        var total: Int64 = 0
        for file in urls {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(values?.fileSize ?? 0)
            let modified = values?.contentModificationDate ?? .distantPast
            entries.append((file, size, modified))
            total += size
        }

        guard total > limitBytes else { return }
        entries.sort { $0.modified < $1.modified }
        for entry in entries {
            try? fm.removeItem(at: entry.url)
            total -= entry.size
            if total <= limitBytes { break }
        }
    }

    private static func cacheKey(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
