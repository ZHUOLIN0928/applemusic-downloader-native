import Foundation
import Network
import Security

/// Loopback-only HTTP server translating AMDL fragmented MP4 playback segments into an HLS v7 VOD playlist for AVPlayer.
public actor LocalHLSProxy {
    private struct ActiveSession: Sendable {
        let stream: StreamInfo
        let streamPath: String
        let client: any AMDLClientProtocol
        let playlistData: Data
    }

    private let secret: String
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var activeSession: ActiveSession?
    private var initDataCache: Data?
    private var segmentCache: [Int: Data] = [:]
    private var segmentLRU: [Int] = []
    private static let maxCachedSegments = 6
    private let queue = DispatchQueue(label: "com.amdl.local-hls-proxy", qos: .userInitiated)

    public init() {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        }
        self.secret = bytes.map { String(format: "%02x", $0) }.joined()
    }

    public func startIfNeeded() async throws -> UInt16 {
        if let listener, listener.state == .ready, port > 0 {
            return port
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)

        let newListener = try NWListener(using: params)
        newListener.newConnectionHandler = { [weak self] connection in
            guard let self else {
                connection.cancel()
                return
            }
            connection.start(queue: self.queue)
            Task {
                await self.handleConnection(connection)
            }
        }

        let readyPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            final class OnceGate: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                func claim() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return false }
                    resumed = true
                    return true
                }
            }
            let gate = OnceGate()
            newListener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if gate.claim() {
                        let p = newListener.port?.rawValue ?? 0
                        continuation.resume(returning: p)
                    }
                case .failed(let error):
                    if gate.claim() {
                        continuation.resume(throwing: error)
                    }
                default:
                    break
                }
            }
            newListener.start(queue: self.queue)
        }

        self.listener = newListener
        self.port = readyPort
        return readyPort
    }

    public func register(
        stream: StreamInfo,
        streamPath: String,
        client: any AMDLClientProtocol
    ) async throws -> URL {
        let listeningPort = try await startIfNeeded()
        let playlist = Self.buildPlaylist(stream: stream)
        let data = Data(playlist.utf8)
        clearMediaCache()
        self.activeSession = ActiveSession(
            stream: stream,
            streamPath: streamPath,
            client: client,
            playlistData: data
        )
        guard let url = URL(string: "http://127.0.0.1:\(listeningPort)/\(secret)/playlist.m3u8") else {
            throw ServiceAPIError(code: "proxy_url_invalid", message: "无法生成本地播放地址")
        }
        return url
    }

    public func clearSession() {
        self.activeSession = nil
        clearMediaCache()
    }

    public func stop() {
        self.activeSession = nil
        clearMediaCache()
        self.listener?.cancel()
        self.listener = nil
        self.port = 0
    }

    public var isListening: Bool {
        listener?.state == .ready && port > 0
    }

    public var cachedSegmentCount: Int {
        segmentCache.count
    }

    private func clearMediaCache() {
        initDataCache = nil
        segmentCache.removeAll()
        segmentLRU.removeAll()
    }

    private func cachedSegment(at index: Int) -> Data? {
        guard let data = segmentCache[index] else { return nil }
        if let pos = segmentLRU.firstIndex(of: index) {
            segmentLRU.remove(at: pos)
            segmentLRU.append(index)
        }
        return data
    }

    private func storeSegment(_ data: Data, at index: Int) {
        segmentCache[index] = data
        if let pos = segmentLRU.firstIndex(of: index) {
            segmentLRU.remove(at: pos)
        }
        segmentLRU.append(index)
        while segmentLRU.count > Self.maxCachedSegments {
            let evicted = segmentLRU.removeFirst()
            segmentCache.removeValue(forKey: evicted)
        }
    }

    public static func buildPlaylist(stream: StreamInfo) -> String {
        let maxDuration = stream.segments.map(\.duration).max() ?? 10.0
        let targetDuration = max(1, Int(ceil(maxDuration)))
        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(targetDuration)",
            "#EXT-X-PLAYLIST-TYPE:VOD",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-MAP:URI=\"init.mp4\""
        ]
        for (index, segment) in stream.segments.enumerated() {
            lines.append(String(format: "#EXTINF:%.6f,", segment.duration))
            lines.append("seg/\(index).m4s")
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    private func handleConnection(_ connection: NWConnection) async {
        defer { connection.cancel() }

        guard let rawRequest = await receiveHTTPRequest(from: connection),
              let parsed = parseHTTPRequest(rawRequest) else {
            return
        }

        let method = parsed.method
        guard method == "GET" || method == "HEAD" else {
            await sendResponse(
                connection: connection,
                status: 405,
                reason: "Method Not Allowed",
                contentType: "text/plain",
                body: Data(),
                isHead: true
            )
            return
        }

        let prefix = "/\(secret)/"
        guard parsed.path.hasPrefix(prefix), let session = activeSession else {
            await sendResponse(
                connection: connection,
                status: 404,
                reason: "Not Found",
                contentType: "text/plain",
                body: Data("Not Found".utf8),
                isHead: method == "HEAD"
            )
            return
        }

        let relative = String(parsed.path.dropFirst(prefix.count))
        let isHead = (method == "HEAD")

        if relative == "playlist.m3u8" {
            await sendBytes(
                connection: connection,
                fullData: session.playlistData,
                contentType: "application/vnd.apple.mpegurl",
                rangeHeader: parsed.rangeHeader,
                isHead: isHead
            )
            return
        }

        if relative == "init.mp4" {
            do {
                let data: Data
                if let cached = initDataCache {
                    data = cached
                } else {
                    let fetched = try await session.client.fetchPlaybackData(path: "\(session.streamPath)/init")
                    if activeSession?.streamPath == session.streamPath {
                        initDataCache = fetched
                    }
                    data = fetched
                }
                await sendBytes(
                    connection: connection,
                    fullData: data,
                    contentType: "audio/mp4",
                    rangeHeader: parsed.rangeHeader,
                    isHead: isHead
                )
            } catch {
                await sendResponse(
                    connection: connection,
                    status: 502,
                    reason: "Bad Gateway",
                    contentType: "text/plain",
                    body: Data(),
                    isHead: isHead
                )
            }
            return
        }

        if relative.hasPrefix("seg/"), relative.hasSuffix(".m4s") {
            let idxString = String(relative.dropFirst(4).dropLast(4))
            guard let idx = Int(idxString), idx >= 0, idx < session.stream.segments.count else {
                await sendResponse(
                    connection: connection,
                    status: 404,
                    reason: "Not Found",
                    contentType: "text/plain",
                    body: Data(),
                    isHead: isHead
                )
                return
            }
            do {
                let data: Data
                if let cached = cachedSegment(at: idx) {
                    data = cached
                } else {
                    let fetched = try await session.client.fetchPlaybackData(path: "\(session.streamPath)/segment/\(idx)")
                    if activeSession?.streamPath == session.streamPath {
                        storeSegment(fetched, at: idx)
                    }
                    data = fetched
                }
                await sendBytes(
                    connection: connection,
                    fullData: data,
                    contentType: "audio/mp4",
                    rangeHeader: parsed.rangeHeader,
                    isHead: isHead
                )
            } catch {
                await sendResponse(
                    connection: connection,
                    status: 502,
                    reason: "Bad Gateway",
                    contentType: "text/plain",
                    body: Data(),
                    isHead: isHead
                )
            }
            return
        }

        await sendResponse(
            connection: connection,
            status: 404,
            reason: "Not Found",
            contentType: "text/plain",
            body: Data(),
            isHead: isHead
        )
    }

    private struct ParsedRequest {
        let method: String
        let path: String
        let rangeHeader: String?
    }

    private func parseHTTPRequest(_ data: Data) -> ParsedRequest? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let target = String(parts[1])
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if name == "range" {
                    rangeHeader = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return ParsedRequest(method: method, path: path, rangeHeader: rangeHeader)
    }

    private func receiveHTTPRequest(from connection: NWConnection, timeout: TimeInterval = 10.0) async -> Data? {
        var buffer = Data()
        let headerEnd = Data("\r\n\r\n".utf8)
        let deadline = Date().addingTimeInterval(timeout)
        while buffer.count < 65_536 {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                return nil
            }
            let chunk: Data? = await withCheckedContinuation { continuation in
                final class OnceGate: @unchecked Sendable {
                    private let lock = NSLock()
                    private var resumed = false
                    func claim() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !resumed else { return false }
                        resumed = true
                        return true
                    }
                }
                let gate = OnceGate()
                let timer = DispatchSource.makeTimerSource(queue: self.queue)
                timer.schedule(deadline: .now() + remaining)
                timer.setEventHandler {
                    if gate.claim() {
                        timer.cancel()
                        connection.cancel()
                        continuation.resume(returning: nil)
                    }
                }
                timer.resume()

                connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { content, _, isComplete, error in
                    guard gate.claim() else { return }
                    timer.cancel()
                    if let content, !content.isEmpty {
                        continuation.resume(returning: content)
                    } else if isComplete || error != nil {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            }
            guard let chunk else { return buffer.isEmpty ? nil : buffer }
            buffer.append(chunk)
            if buffer.range(of: headerEnd) != nil {
                return buffer
            }
        }
        return buffer
    }

    private func sendBytes(
        connection: NWConnection,
        fullData: Data,
        contentType: String,
        rangeHeader: String?,
        isHead: Bool
    ) async {
        let total = fullData.count
        if let rangeHeader, let range = parseByteRange(rangeHeader, totalLength: total) {
            let slice = fullData[range.lowerBound...range.upperBound]
            let headers = [
                "HTTP/1.1 206 Partial Content",
                "Content-Type: \(contentType)",
                "Accept-Ranges: bytes",
                "Content-Range: bytes \(range.lowerBound)-\(range.upperBound)/\(total)",
                "Content-Length: \(slice.count)",
                "Cache-Control: no-store",
                "Connection: close",
                "",
                ""
            ].joined(separator: "\r\n")
            let headerData = Data(headers.utf8)
            await sendRaw(connection: connection, data: headerData)
            if !isHead && !slice.isEmpty {
                await sendRaw(connection: connection, data: slice)
            }
            return
        }

        await sendResponse(
            connection: connection,
            status: 200,
            reason: "OK",
            contentType: contentType,
            body: fullData,
            isHead: isHead
        )
    }

    private func parseByteRange(_ header: String, totalLength: Int) -> ClosedRange<Int>? {
        guard totalLength > 0, header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = header.dropFirst(6).split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let startStr = parts[0].trimmingCharacters(in: .whitespaces)
        let endStr = parts[1].trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty, let suffix = Int(endStr), suffix > 0 {
            let start = max(0, totalLength - suffix)
            return start...(totalLength - 1)
        }
        guard let start = Int(startStr), start >= 0, start < totalLength else { return nil }
        let end: Int
        if endStr.isEmpty {
            end = totalLength - 1
        } else if let parsedEnd = Int(endStr), parsedEnd >= start {
            end = min(parsedEnd, totalLength - 1)
        } else {
            return nil
        }
        return start...end
    }

    private func sendResponse(
        connection: NWConnection,
        status: Int,
        reason: String,
        contentType: String,
        body: Data,
        isHead: Bool
    ) async {
        let headers = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: \(contentType)",
            "Accept-Ranges: bytes",
            "Content-Length: \(body.count)",
            "Cache-Control: no-store",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        let headerData = Data(headers.utf8)
        await sendRaw(connection: connection, data: headerData)
        if !isHead && !body.isEmpty {
            await sendRaw(connection: connection, data: body)
        }
    }

    private func sendRaw(connection: NWConnection, data: Data) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            connection.send(content: data, completion: .contentProcessed { _ in
                continuation.resume()
            })
        }
    }
}
