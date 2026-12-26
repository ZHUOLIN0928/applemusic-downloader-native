import Foundation

public protocol AMDLClientProtocol: Sendable {
    // Native service & auth
    func getState() async throws -> NativeStateResponse
    func setDownloadDirectory(_ path: String) async throws -> DownloadDirectoryResponse
    func getProcessing(scope: String?) async throws -> ProcessingResponse
    func login(email: String, password: String) async throws -> AuthSnapshot
    func submitTwoFactor(code: String) async throws -> AuthSnapshot
    func getInteraction() async throws -> AuthInteraction?
    func answerInteraction(_ answer: InteractionAnswer) async throws
    func cancelLogin() async throws -> AuthSnapshot
    func recheck() async throws -> AuthSnapshot
    func retryRuntime() async throws -> AuthSnapshot
    func signOut() async throws -> AuthSnapshot
    func getJobLocation(id: String) async throws -> JobLocation

    // Playback & media
    func startPlayback(songId: String, region: String) async throws -> PlaybackStartResponse
    func stopPlayback() async throws
    func fetchPlaybackData(path: String) async throws -> Data
    func fetchLyrics(region: String, songId: String) async throws -> LyricsResponse?
    func fetchMotionCover(region: String, kind: String, id: String) async throws -> Data?

    // Catalog
    func getCatalogSession() async throws -> CatalogSession
    func getCatalogHome(region: String, offset: Int) async throws -> BrowseResponse
    func getCatalogDiscover(region: String) async throws -> BrowseResponse
    func getCatalogLibrary(region: String, offset: Int) async throws -> BrowseResponse
    func getCatalogLibraryDetail(region: String, id: String, offset: Int) async throws -> BrowseResponse
    func getCatalogSearch(region: String, term: String, type: String, offset: Int) async throws -> BrowseResponse
    func getCatalogDetail(region: String, type: String, id: String, offset: Int) async throws -> BrowseResponse
    func getCatalogArtistAlbums(region: String, id: String, offset: Int) async throws -> BrowseResponse
    func getCatalogRecommendation(region: String, id: String, offset: Int) async throws -> BrowseResponse
    func resolveBrowserDownload(url: String) async throws -> ResolveDownloadResponse

    // Settings & Jobs
    func getCapabilities() async throws -> CapabilitiesResponse
    func getDownloadSettings() async throws -> DownloadPreferencesResponse
    func saveDownloadSettings(_ preferences: DownloadPreferences) async throws -> DownloadPreferencesResponse
    func resetDownloadSettings() async throws -> DownloadPreferencesResponse
    func getDownloadConcurrency() async throws -> DownloadConcurrencyResponse
    func saveDownloadConcurrency(_ concurrency: Int) async throws -> DownloadConcurrencyResponse
    func listJobs(limit: Int, summary: Bool) async throws -> JobsListResponse
    func createJobs(_ request: CreateJobsRequest) async throws -> CreateJobsResponse
    func getJob(id: String) async throws -> Job
    func getJobItems(id: String, offset: Int, limit: Int) async throws -> JobItemsResponse
    func cancelJob(id: String) async throws
    func retryJob(id: String) async throws
    func deleteJob(id: String, deleteFiles: Bool) async throws
}

public extension AMDLClientProtocol {
    func getProcessing() async throws -> ProcessingResponse {
        try await getProcessing(scope: nil)
    }

    func getCatalogHome(region: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogHome(region: region, offset: offset)
    }

    func getCatalogLibrary(region: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogLibrary(region: region, offset: offset)
    }

    func getCatalogLibraryDetail(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogLibraryDetail(region: region, id: id, offset: offset)
    }

    func getCatalogSearch(region: String, term: String, type: String = "songs", offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogSearch(region: region, term: term, type: type, offset: offset)
    }

    func getCatalogDetail(region: String, type: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogDetail(region: region, type: type, id: id, offset: offset)
    }

    func getCatalogArtistAlbums(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogArtistAlbums(region: region, id: id, offset: offset)
    }

    func getCatalogRecommendation(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await getCatalogRecommendation(region: region, id: id, offset: offset)
    }

    func listJobs(limit: Int = 100, summary: Bool = true) async throws -> JobsListResponse {
        try await listJobs(limit: limit, summary: summary)
    }

    func getJobItems(id: String, offset: Int = 0, limit: Int = 100) async throws -> JobItemsResponse {
        try await getJobItems(id: id, offset: offset, limit: limit)
    }
}

public actor AMDLClient: AMDLClientProtocol {
    private struct ErrorEnvelope: Decodable {
        struct ErrorBody: Decodable {
            let code: String?
            let message: String?
            let action: String?
        }
        let error: ErrorBody?
        let runtime: RuntimeState?
    }

    private struct LoginPayload: Encodable {
        let appleEmail: String
        let applePassword: String
    }

    private struct TwoFactorPayload: Encodable {
        let code: String
    }

    private struct DownloadDirectoryPayload: Encodable {
        let directory: String
    }

    private struct ConcurrencyPayload: Encodable {
        let downloadConcurrency: Int
    }

    private struct ResolvePayload: Encodable {
        let url: String
    }

    private let baseURL: URL
    private let token: String
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public init(baseURL: URL, token: String, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.token = token
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 90
            config.timeoutIntervalForResource = 180
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    private func makeURL(path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw ServiceAPIError(code: "invalid_base_url", message: "无效的服务地址")
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + (path.hasPrefix("/") ? path : "/\(path)")
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            throw ServiceAPIError(code: "invalid_url", message: "无效的请求路径")
        }
        return url
    }

    private func request<T: Decodable>(
        method: String = "GET",
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        timeout: TimeInterval = 90,
        allowEmpty204: Bool = false
    ) async throws -> T {
        let url = try makeURL(path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceAPIError(code: "native_api_response_invalid", message: "服务响应无效")
        }

        if http.statusCode == 204, allowEmpty204 {
            if let empty = Data("{}".utf8) as Data?, let decoded = try? decoder.decode(T.self, from: empty) {
                return decoded
            }
        }

        if !(200...299).contains(http.statusCode) {
            if let env = try? decoder.decode(ErrorEnvelope.self, from: data) {
                throw ServiceAPIError(
                    code: env.error?.code ?? "native_api_failed",
                    message: env.error?.message ?? "请求失败（HTTP \(http.statusCode)）",
                    action: env.error?.action,
                    httpStatus: http.statusCode,
                    runtime: env.runtime
                )
            }
            throw ServiceAPIError(
                code: "native_api_failed",
                message: "请求失败（HTTP \(http.statusCode)）",
                httpStatus: http.statusCode
            )
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw ServiceAPIError(
                code: "native_api_response_invalid",
                message: "服务返回数据解析失败",
                httpStatus: http.statusCode
            )
        }
    }

    private func requestVoid(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        timeout: TimeInterval = 90
    ) async throws {
        let url = try makeURL(path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceAPIError(code: "native_api_response_invalid", message: "服务响应无效")
        }
        if !(200...299).contains(http.statusCode) {
            if let env = try? decoder.decode(ErrorEnvelope.self, from: data) {
                throw ServiceAPIError(
                    code: env.error?.code ?? "native_api_failed",
                    message: env.error?.message ?? "请求失败（HTTP \(http.statusCode)）",
                    action: env.error?.action,
                    httpStatus: http.statusCode,
                    runtime: env.runtime
                )
            }
            throw ServiceAPIError(
                code: "native_api_failed",
                message: "请求失败（HTTP \(http.statusCode)）",
                httpStatus: http.statusCode
            )
        }
    }

    // MARK: - Native Service & Auth

    public func getState() async throws -> NativeStateResponse {
        try await request(path: "/api/native/state", timeout: 10)
    }

    public func setDownloadDirectory(_ path: String) async throws -> DownloadDirectoryResponse {
        let body = try encoder.encode(DownloadDirectoryPayload(directory: path))
        return try await request(method: "PUT", path: "/api/native/download-directory", body: body)
    }

    public func getProcessing(scope: String? = nil) async throws -> ProcessingResponse {
        let query = scope.map { [URLQueryItem(name: "scope", value: $0)] } ?? []
        return try await request(path: "/api/native/processing", query: query)
    }

    public func login(email: String, password: String) async throws -> AuthSnapshot {
        let body = try encoder.encode(LoginPayload(appleEmail: email, applePassword: password))
        return try await request(method: "POST", path: "/api/native/login", body: body)
    }

    public func submitTwoFactor(code: String) async throws -> AuthSnapshot {
        let body = try encoder.encode(TwoFactorPayload(code: code))
        return try await request(method: "POST", path: "/api/native/two-factor", body: body)
    }

    public func getInteraction() async throws -> AuthInteraction? {
        let envelope: InteractionEnvelope = try await request(path: "/api/native/interaction", timeout: 10)
        return envelope.interaction
    }

    public func answerInteraction(_ answer: InteractionAnswer) async throws {
        let body = try encoder.encode(answer)
        try await requestVoid(method: "POST", path: "/api/native/interaction", body: body, timeout: 15)
    }

    public func cancelLogin() async throws -> AuthSnapshot {
        try await request(method: "POST", path: "/api/native/cancel-login")
    }

    public func recheck() async throws -> AuthSnapshot {
        try await request(method: "POST", path: "/api/native/recheck")
    }

    public func retryRuntime() async throws -> AuthSnapshot {
        try await request(method: "POST", path: "/api/native/retry", timeout: 180)
    }

    public func signOut() async throws -> AuthSnapshot {
        try await request(method: "POST", path: "/api/native/sign-out", timeout: 20)
    }

    public func getJobLocation(id: String) async throws -> JobLocation {
        try await request(path: "/api/native/jobs/\(id)/location")
    }

    // MARK: - Playback & Media

    public func startPlayback(songId: String, region: String) async throws -> PlaybackStartResponse {
        let body = try encoder.encode(PlaybackStartRequest(id: songId, region: region))
        return try await request(method: "POST", path: "/api/native/playback", body: body, timeout: 60)
    }

    public func stopPlayback() async throws {
        try await requestVoid(method: "DELETE", path: "/api/native/playback", timeout: 10)
    }

    public func fetchPlaybackData(path: String) async throws -> Data {
        let url = try makeURL(path: path)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 45
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ServiceAPIError(code: "native_playback_segment_failed", message: "音频分片拉取失败")
        }
        return data
    }

    public func fetchLyrics(region: String, songId: String) async throws -> LyricsResponse? {
        let url = try makeURL(path: "/api/native/lyrics/\(region)/\(songId)")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200, !data.isEmpty else { return nil }
        return try? decoder.decode(LyricsResponse.self, from: data)
    }

    public func fetchMotionCover(region: String, kind: String, id: String) async throws -> Data? {
        let url = try makeURL(path: "/api/native/motion-cover/\(region)/\(kind)/\(id)")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 16
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200, !data.isEmpty, data.count <= 12 * 1024 * 1024 else { return nil }
        return data
    }

    // MARK: - Catalog

    public func getCatalogSession() async throws -> CatalogSession {
        try await request(path: "/api/v1/catalog/session", timeout: 15)
    }

    public func getCatalogHome(region: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/home",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func getCatalogDiscover(region: String) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/discover",
            query: [URLQueryItem(name: "region", value: region)]
        )
    }

    public func getCatalogLibrary(region: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/library",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func getCatalogLibraryDetail(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/library-detail",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func getCatalogSearch(region: String, term: String, type: String = "songs", offset: Int = 0) async throws -> BrowseResponse {
        var query = [
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        if !type.isEmpty && type != "all" {
            query.append(URLQueryItem(name: "type", value: type))
        }
        return try await request(path: "/api/v1/catalog/search", query: query)
    }

    public func getCatalogDetail(region: String, type: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/detail",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "type", value: type),
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func getCatalogArtistAlbums(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/artist-albums",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func getCatalogRecommendation(region: String, id: String, offset: Int = 0) async throws -> BrowseResponse {
        try await request(
            path: "/api/v1/catalog/recommendation",
            query: [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "offset", value: String(offset))
            ]
        )
    }

    public func resolveBrowserDownload(url: String) async throws -> ResolveDownloadResponse {
        let body = try encoder.encode(ResolvePayload(url: url))
        return try await request(method: "POST", path: "/api/v1/browser-download/resolve", body: body)
    }

    // MARK: - Settings & Jobs

    public func getCapabilities() async throws -> CapabilitiesResponse {
        try await request(path: "/api/v1/capabilities", timeout: 15)
    }

    public func getDownloadSettings() async throws -> DownloadPreferencesResponse {
        try await request(path: "/api/v1/settings/download")
    }

    public func saveDownloadSettings(_ preferences: DownloadPreferences) async throws -> DownloadPreferencesResponse {
        let body = try encoder.encode(preferences)
        return try await request(method: "PUT", path: "/api/v1/settings/download", body: body)
    }

    public func resetDownloadSettings() async throws -> DownloadPreferencesResponse {
        try await request(method: "DELETE", path: "/api/v1/settings/download")
    }

    public func getDownloadConcurrency() async throws -> DownloadConcurrencyResponse {
        try await request(path: "/api/v1/settings/download-concurrency")
    }

    public func saveDownloadConcurrency(_ concurrency: Int) async throws -> DownloadConcurrencyResponse {
        let body = try encoder.encode(ConcurrencyPayload(downloadConcurrency: concurrency))
        return try await request(method: "PUT", path: "/api/v1/settings/download-concurrency", body: body)
    }

    public func listJobs(limit: Int = 100, summary: Bool = true) async throws -> JobsListResponse {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if summary {
            query.append(URLQueryItem(name: "summary", value: "true"))
        }
        return try await request(path: "/api/v1/jobs", query: query)
    }

    public func createJobs(_ request: CreateJobsRequest) async throws -> CreateJobsResponse {
        let body = try encoder.encode(request)
        return try await self.request(method: "POST", path: "/api/v1/jobs", body: body)
    }

    public func getJob(id: String) async throws -> Job {
        try await request(path: "/api/v1/jobs/\(id)")
    }

    public func getJobItems(id: String, offset: Int = 0, limit: Int = 100) async throws -> JobItemsResponse {
        try await request(
            path: "/api/v1/jobs/\(id)/items",
            query: [
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
    }

    public func cancelJob(id: String) async throws {
        try await requestVoid(method: "POST", path: "/api/v1/jobs/\(id)/cancel")
    }

    public func retryJob(id: String) async throws {
        try await requestVoid(method: "POST", path: "/api/v1/jobs/\(id)/retry")
    }

    public func deleteJob(id: String, deleteFiles: Bool) async throws {
        let path = deleteFiles ? "/api/v1/jobs/\(id)" : "/api/v1/jobs/\(id)/record"
        try await requestVoid(method: "DELETE", path: path)
    }
}
