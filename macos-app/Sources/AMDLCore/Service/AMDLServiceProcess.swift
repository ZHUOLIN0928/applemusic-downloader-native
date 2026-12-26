import Foundation
import Security

public enum AMDLServiceError: Error, Sendable, Equatable, LocalizedError {
    case binaryNotFound(String)
    case manifestNotFound(String)
    case startupTimeout
    case startupFailed(code: String)
    case protocolInvalid
    case processClosed

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let path):
            return "未找到核心服务可执行文件：\(path)"
        case .manifestNotFound(let path):
            return "未找到运行环境清单：\(path)"
        case .startupTimeout:
            return "核心服务启动超时"
        case .startupFailed(let code):
            return "核心服务启动失败：\(code)"
        case .protocolInvalid:
            return "核心服务返回了无效的握手数据"
        case .processClosed:
            return "核心服务进程已意外退出"
        }
    }
}

public struct AMDLBundlePaths: Sendable, Equatable {
    public var executableURL: URL
    public var manifestURL: URL
    public var toolDirectoryURL: URL

    public init(executableURL: URL, manifestURL: URL, toolDirectoryURL: URL) {
        self.executableURL = executableURL
        self.manifestURL = manifestURL
        self.toolDirectoryURL = toolDirectoryURL
    }
}

public enum AMDLBundleLocator {
    public static func locate(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> AMDLBundlePaths? {
        let fm = FileManager.default

        if let envExec = environment["AMDL_SERVICE_BIN"],
           let envManifest = environment["AMDL_NATIVE_MANIFEST"],
           !envExec.isEmpty, !envManifest.isEmpty {
            let execURL = URL(fileURLWithPath: envExec)
            let manifestURL = URL(fileURLWithPath: envManifest)
            let toolURL: URL
            if let envTool = environment["AMDL_TOOL_DIR"], !envTool.isEmpty {
                toolURL = URL(fileURLWithPath: envTool)
            } else {
                toolURL = execURL.deletingLastPathComponent()
            }
            if fm.isExecutableFile(atPath: execURL.path), fm.fileExists(atPath: manifestURL.path) {
                return AMDLBundlePaths(executableURL: execURL, manifestURL: manifestURL, toolDirectoryURL: toolURL)
            }
        }

        guard let resources = bundle.resourceURL else { return nil }
        let manifestURL = resources.appendingPathComponent("native-runtime/bundle.json")
        let toolURL = resources.appendingPathComponent("bin")
        let candidateExecutables = [
            resources.appendingPathComponent("bin/amdl-service"),
            resources.appendingPathComponent("amdl-service")
        ]
        for execURL in candidateExecutables {
            if fm.isExecutableFile(atPath: execURL.path), fm.fileExists(atPath: manifestURL.path) {
                return AMDLBundlePaths(executableURL: execURL, manifestURL: manifestURL, toolDirectoryURL: toolURL)
            }
        }
        return nil
    }
}

public func locateUnusedLoopbackPort() -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return 0 }
    defer { close(fd) }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

    let bindResult = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard bindResult == 0 else { return 0 }

    var assigned = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameResult = withUnsafeMutablePointer(to: &assigned) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            getsockname(fd, $0, &len)
        }
    }
    guard nameResult == 0 else { return 0 }
    return Int(UInt16(bigEndian: assigned.sin_port))
}

public actor AMDLServiceProcess {
    public struct HandshakeResult: Sendable, Equatable {
        public var baseURL: URL
        public var version: String
        public var port: Int
        public var token: String
    }

    private struct HandshakePayload: Decodable {
        let nativeServer: Bool?
        let version: String?
        let port: Int?
        let code: String?
    }

    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var exitWaiters: [CheckedContinuation<Int32, Never>] = []
    private var exitCode: Int32?

    public private(set) var handshake: HandshakeResult?
    public var isRunning: Bool { process?.isRunning ?? false }

    public init() {}

    public static func generateAccessToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in bytes.indices {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public func start(
        paths: AMDLBundlePaths,
        dataDirectory: URL,
        outputDirectory: URL,
        guestPort: Int = locateUnusedLoopbackPort(),
        startupTimeout: Duration = .seconds(30)
    ) async throws -> HandshakeResult {
        if let handshake, isRunning {
            return handshake
        }
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: paths.executableURL.path) else {
            throw AMDLServiceError.binaryNotFound(paths.executableURL.path)
        }
        guard fm.fileExists(atPath: paths.manifestURL.path) else {
            throw AMDLServiceError.manifestNotFound(paths.manifestURL.path)
        }

        try fm.createDirectory(at: dataDirectory, withIntermediateDirectories: true)

        let token = Self.generateAccessToken()
        let proc = Process()
        proc.executableURL = paths.executableURL
        proc.arguments = [
            "__native-desktop",
            "--manifest", paths.manifestURL.path,
            "--data-dir", dataDirectory.path,
            "--output-dir", outputDirectory.path,
            "--guest-port", String(guestPort)
        ]

        var cleanEnv: [String: String] = [
            "HOME": NSHomeDirectory(),
            "TMPDIR": NSTemporaryDirectory(),
            "PATH": paths.toolDirectoryURL.path
        ]
        if ProcessInfo.processInfo.environment["AMDL_EXPERIMENTAL_LITE_BATCH"] == "1" {
            cleanEnv["AMDL_EXPERIMENTAL_LITE_BATCH"] = "1"
        }
        proc.environment = cleanEnv

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        self.exitCode = nil
        proc.terminationHandler = { [weak self] terminated in
            let code = terminated.terminationStatus
            Task {
                await self?.handleTermination(status: code)
            }
        }

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe

        // Drain stderr continuously so the child never blocks on a full pipe buffer.
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }

        try proc.run()

        // Send API access token handshake line on stdin.
        let tokenLine = "{\"apiAccessToken\":\"\(token)\"}\n"
        if let tokenData = tokenLine.data(using: .utf8) {
            try inPipe.fileHandleForWriting.write(contentsOf: tokenData)
        }

        let result = try await waitForHandshake(
            outHandle: outPipe.fileHandleForReading,
            token: token,
            timeout: startupTimeout
        )
        // Drain stdout continuously after handshake so the child never blocks on a full 64KB pipe buffer.
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }
        self.handshake = result
        return result
    }

    private func handleTermination(status: Int32) {
        self.exitCode = status
        self.handshake = nil
        self.stderrPipe?.fileHandleForReading.readabilityHandler = nil
        self.stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        let waiters = self.exitWaiters
        self.exitWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: status)
        }
    }

    private func waitForHandshake(
        outHandle: FileHandle,
        token: String,
        timeout: Duration
    ) async throws -> HandshakeResult {
        let queue = DispatchQueue(label: "com.amdl.service.handshake", qos: .userInitiated)
        let components = timeout.components
        let timeoutSeconds = max(0.05, Double(components.seconds) + Double(components.attoseconds) / 1e18)

        final class OnceGate: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                guard !done else { return false }
                done = true
                return true
            }
        }

        do {
            return try await withCheckedThrowingContinuation { continuation in
                let gate = OnceGate()
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now() + timeoutSeconds)
                timer.setEventHandler {
                    if gate.claim() {
                        timer.cancel()
                        continuation.resume(throwing: AMDLServiceError.startupTimeout)
                    }
                }
                timer.resume()

                queue.async {
                    var buffer = Data()
                    let maxBufferBytes = 131_072
                    while true {
                        let chunk = outHandle.availableData
                        if chunk.isEmpty {
                            if gate.claim() {
                                timer.cancel()
                                continuation.resume(throwing: AMDLServiceError.processClosed)
                            }
                            return
                        }
                        buffer.append(chunk)
                        if buffer.count > maxBufferBytes {
                            if gate.claim() {
                                timer.cancel()
                                continuation.resume(throwing: AMDLServiceError.protocolInvalid)
                            }
                            return
                        }
                        while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                            let lineData = buffer[..<newlineIndex]
                            buffer.removeSubrange(...newlineIndex)
                            guard let payload = try? JSONDecoder().decode(HandshakePayload.self, from: lineData) else {
                                continue
                            }
                            if payload.nativeServer == false {
                                if gate.claim() {
                                    timer.cancel()
                                    continuation.resume(throwing: AMDLServiceError.startupFailed(code: payload.code ?? "native_service_unavailable"))
                                }
                                return
                            }
                            if payload.nativeServer == true {
                                guard let version = payload.version,
                                      let port = payload.port,
                                      (1...65535).contains(port),
                                      let url = URL(string: "http://127.0.0.1:\(port)") else {
                                    if gate.claim() {
                                        timer.cancel()
                                        continuation.resume(throwing: AMDLServiceError.protocolInvalid)
                                    }
                                    return
                                }
                                if gate.claim() {
                                    timer.cancel()
                                    continuation.resume(returning: HandshakeResult(baseURL: url, version: version, port: port, token: token))
                                }
                                return
                            }
                        }
                    }
                }
            }
        } catch {
            await self.shutdown(gracePeriod: .seconds(2))
            throw error
        }
    }

    public func shutdown(gracePeriod: Duration = .seconds(15)) async {
        guard let proc = self.process else { return }
        if !proc.isRunning {
            cleanupPipes()
            self.process = nil
            self.handshake = nil
            return
        }

        // Closing stdin sends EOF so amdl-service cancels jobs, flushes SQLite, and stops QEMU gracefully.
        try? self.stdinPipe?.fileHandleForWriting.close()

        let exited = await waitForExit(timeout: gracePeriod)
        if !exited, proc.isRunning {
            proc.terminate()
            let termExited = await waitForExit(timeout: .seconds(3))
            if !termExited, proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
                _ = await waitForExit(timeout: .seconds(2))
            }
        }

        cleanupPipes()
        self.process = nil
        self.handshake = nil
    }

    private func waitForExit(timeout: Duration) async -> Bool {
        if self.exitCode != nil || !(self.process?.isRunning ?? false) {
            return true
        }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await self.awaitExitContinuation()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    private func awaitExitContinuation() async {
        if self.exitCode != nil || !(self.process?.isRunning ?? false) {
            return
        }
        _ = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            self.exitWaiters.append(continuation)
        }
    }

    private func cleanupPipes() {
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        try? stdinPipe?.fileHandleForWriting.close()
        try? stdoutPipe?.fileHandleForReading.close()
        try? stderrPipe?.fileHandleForReading.close()
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
    }
}
