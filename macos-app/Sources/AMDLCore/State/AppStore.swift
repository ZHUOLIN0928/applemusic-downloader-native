import AppKit
import Foundation
import Observation

public enum AppearanceMode: String, CaseIterable, Sendable, Equatable {
    case system
    case light
    case dark
}

@MainActor
@Observable
public final class AppStore {
    public let toast = ToastStore()
    public let auth = AuthStore()
    public let catalog = CatalogStore()
    public let downloads = DownloadsStore()
    public let player = AudioPlayerEngine()
    public let nowPlaying = NowPlayingBridge()
    public let artworkCache = ArtworkCache.shared
    public let updateChecker = ReleaseUpdateChecker()

    public var runtimeState: RuntimeState = RuntimeState()
    public var serviceError: String?
    public var isBooting: Bool = true
    public var serviceVersion: String?
    public private(set) var isAppActive: Bool = true
    public private(set) var consecutivePollFailures: Int = 0
    private var hasEverBeenReady: Bool = false
    private var usingManagedProcess: Bool = false
    private var activityObservers: [NSObjectProtocol] = []

    public var appearanceMode: AppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceKey)
        }
    }

    public var autoMotionCover: Bool {
        didSet {
            UserDefaults.standard.set(autoMotionCover, forKey: Self.motionCoverKey)
        }
    }

    public private(set) var serviceProcess = AMDLServiceProcess()
    public private(set) var client: (any AMDLClientProtocol)?

    private var statePollingTask: Task<Void, Never>?

    private static let appearanceKey = "amdl.appearanceMode"
    private static let motionCoverKey = "amdl.autoMotionCover"

    public init() {
        let savedAppearance = UserDefaults.standard.string(forKey: Self.appearanceKey)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        self.appearanceMode = savedAppearance
        if UserDefaults.standard.object(forKey: Self.motionCoverKey) != nil {
            self.autoMotionCover = UserDefaults.standard.bool(forKey: Self.motionCoverKey)
        } else {
            self.autoMotionCover = true
        }
        self.nowPlaying.attach(to: self.player)
        self.auth.onSignedOut = { [weak self] in
            guard let self else { return }
            self.player.stop()
            self.catalog.clearAuthenticatedData()
        }
        installActivityObservers()
    }

    private func installActivityObservers() {
        let center = NotificationCenter.default
        let becameActive = center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isAppActive = true
                self.downloads.isAppActive = true
            }
        }
        let resignedActive = center.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isAppActive = false
                self.downloads.isAppActive = false
            }
        }
        activityObservers = [becameActive, resignedActive]
    }

    public func configureMockClient(_ mockClient: any AMDLClientProtocol) {
        self.client = mockClient
        self.auth.bind(client: mockClient)
        self.catalog.bind(client: mockClient)
        self.downloads.bind(client: mockClient, toast: self.toast)
    }

    public func start() async {
        isBooting = true
        serviceError = nil

        if ProcessInfo.processInfo.arguments.contains("--ui-preview") {
            let previewClient = PreviewMockClient()
            self.serviceVersion = "1.1.0-beta.2"
            self.client = previewClient
            self.auth.bind(client: previewClient)
            self.catalog.bind(client: previewClient)
            self.downloads.bind(client: previewClient, toast: self.toast)
            await syncState()
            isBooting = false
            downloads.startPolling()
            await downloads.loadSettingsAndCapabilities()
            await downloads.refreshJobs()
            await catalog.loadDiscover()
            await catalog.loadLibrary()
            return
        }

        guard let paths = AMDLBundleLocator.locate() else {
            isBooting = false
            serviceError = "未找到内置核心服务（amdl-service / native-runtime）"
            return
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AMDLNative", isDirectory: true)
        let dataDir = appSupport.appendingPathComponent("data", isDirectory: true)
        let defaultOutput = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Apple Music Downloads", isDirectory: true)

        do {
            let handshake = try await serviceProcess.start(
                paths: paths,
                dataDirectory: dataDir,
                outputDirectory: defaultOutput
            )
            self.serviceVersion = handshake.version
            self.usingManagedProcess = true
            let concreteClient = AMDLClient(baseURL: handshake.baseURL, token: handshake.token)
            self.client = concreteClient
            self.auth.bind(client: concreteClient)
            self.catalog.bind(client: concreteClient)
            self.downloads.bind(client: concreteClient, toast: self.toast)

            await syncState()
            isBooting = false
            startStatePolling()
            downloads.startPolling()
            await downloads.loadSettingsAndCapabilities()
            if runtimeState.isReady {
                await catalog.loadDiscover()
            }
        } catch {
            isBooting = false
            serviceError = error.localizedDescription
        }
    }

    public func syncState() async {
        guard let client else { return }
        do {
            let wasReady = self.runtimeState.isReady
            let wasAuthenticated = self.auth.snapshot.isAuthenticated
            let state = try await client.getState()
            self.runtimeState = state.runtime
            self.downloads.downloadDirectory = state.downloadDirectory
            self.auth.updateSnapshot(state.session)
            self.consecutivePollFailures = 0
            self.serviceError = nil
            if state.runtime.isReady {
                self.hasEverBeenReady = true
            }

            let prevRegion = catalog.region
            if let region = state.session.region, !region.isEmpty, state.session.isAuthenticated {
                await catalog.adoptSessionRegion(region)
            }
            let regionAdopted = catalog.region != prevRegion

            if !wasReady && state.runtime.isReady {
                await downloads.loadSettingsAndCapabilities()
                await downloads.refreshJobs()
                if !regionAdopted && (catalog.discoverData == nil || catalog.errorMessage != nil) {
                    await catalog.refreshCurrent()
                }
            } else if !wasAuthenticated && state.session.isAuthenticated {
                await catalog.loadLibrary()
                if !regionAdopted {
                    await catalog.refreshCurrent()
                }
            }
            if state.session.isAuthenticated && catalog.libraryPlaylists == nil {
                Task { [weak self] in
                    await self?.catalog.loadSidebarLibraryIfNeeded()
                }
            }
        } catch {
            self.consecutivePollFailures += 1
            let processExited: Bool
            if usingManagedProcess {
                processExited = !(await serviceProcess.isRunning)
            } else {
                processExited = false
            }
            if !hasEverBeenReady || consecutivePollFailures >= 3 || processExited {
                self.serviceError = error.localizedDescription
            } else {
                print("[AppStore] transient /state poll failure (\(consecutivePollFailures)/3): \(error.localizedDescription)")
            }
        }
    }

    public func retryRuntime() async {
        guard let client else {
            await start()
            return
        }
        do {
            let nextAuth = try await client.retryRuntime()
            auth.updateSnapshot(nextAuth)
            await syncState()
            toast.show("已重新连接运行环境", style: .success)
        } catch {
            serviceError = error.localizedDescription
            toast.show(error.localizedDescription, style: .error)
        }
    }

    public func exportDiagnostics(to destination: URL) async throws {
        var payload: [String: Any] = [
            "appVersion": serviceVersion ?? "unknown",
            "runtime": [
                "runtime": runtimeState.runtime,
                "phase": runtimeState.phase,
                "stage": runtimeState.stage ?? "",
                "code": runtimeState.code ?? "",
                "guestMachine": runtimeState.guestMachine ?? "",
                "accelerator": runtimeState.accelerator ?? "",
                "sessionVerified": runtimeState.sessionVerified
            ],
            "authState": auth.snapshot.state,
            "activeJobs": downloads.activeCount,
            "totalJobs": downloads.jobs.count
        ]
        if let lastFailure = auth.snapshot.diagnostics?.lastFailure {
            payload["lastFailure"] = [
                "stage": lastFailure.stage,
                "outcome": lastFailure.outcome,
                "code": lastFailure.code ?? ""
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: destination, options: .atomic)
        toast.show("诊断信息已导出", style: .success)
    }

    public func shutdown() async {
        for token in activityObservers {
            NotificationCenter.default.removeObserver(token)
        }
        activityObservers.removeAll()
        statePollingTask?.cancel()
        statePollingTask = nil
        usingManagedProcess = false
        downloads.stopPolling()
        player.stop()
        await serviceProcess.shutdown()
    }

    private func startStatePolling() {
        statePollingTask?.cancel()
        statePollingTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval: Duration
                if let self {
                    if !self.runtimeState.isReady || self.auth.snapshot.state == "checking" {
                        interval = .milliseconds(450)
                    } else if self.isAppActive {
                        interval = .milliseconds(2500)
                    } else {
                        interval = .seconds(10)
                    }
                } else {
                    return
                }
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                await self.syncState()
            }
        }
    }
}
