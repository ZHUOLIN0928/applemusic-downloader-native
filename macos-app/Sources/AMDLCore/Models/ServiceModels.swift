import Foundation

public struct RuntimeState: Codable, Sendable, Equatable {
    public var runtime: String
    public var phase: String
    public var stage: String?
    public var code: String?
    public var processExitCode: UInt32?
    public var guestBootEvent: String?
    public var guestMachine: String?
    public var regions: [String]
    public var sessionVerified: Bool
    public var authState: String?
    public var gracefulStop: Bool?
    public var accelerator: String?
    public var acceleratorFallback: String?
    public var bundleVerifyMs: Int64?
    public var statePrepareMs: Int64?
    public var guestBootMs: Int64?

    public init(
        runtime: String = "native",
        phase: String = "stopped",
        stage: String? = nil,
        code: String? = nil,
        processExitCode: UInt32? = nil,
        guestBootEvent: String? = nil,
        guestMachine: String? = nil,
        regions: [String] = [],
        sessionVerified: Bool = false,
        authState: String? = nil,
        gracefulStop: Bool? = nil,
        accelerator: String? = nil,
        acceleratorFallback: String? = nil,
        bundleVerifyMs: Int64? = nil,
        statePrepareMs: Int64? = nil,
        guestBootMs: Int64? = nil
    ) {
        self.runtime = runtime
        self.phase = phase
        self.stage = stage
        self.code = code
        self.processExitCode = processExitCode
        self.guestBootEvent = guestBootEvent
        self.guestMachine = guestMachine
        self.regions = regions
        self.sessionVerified = sessionVerified
        self.authState = authState
        self.gracefulStop = gracefulStop
        self.accelerator = accelerator
        self.acceleratorFallback = acceleratorFallback
        self.bundleVerifyMs = bundleVerifyMs
        self.statePrepareMs = statePrepareMs
        self.guestBootMs = guestBootMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.runtime = try c.decodeIfPresent(String.self, forKey: .runtime) ?? "native"
        self.phase = try c.decodeIfPresent(String.self, forKey: .phase) ?? "stopped"
        self.stage = try c.decodeIfPresent(String.self, forKey: .stage)
        self.code = try c.decodeIfPresent(String.self, forKey: .code)
        self.processExitCode = try c.decodeIfPresent(UInt32.self, forKey: .processExitCode)
        self.guestBootEvent = try c.decodeIfPresent(String.self, forKey: .guestBootEvent)
        self.guestMachine = try c.decodeIfPresent(String.self, forKey: .guestMachine)
        self.regions = try c.decodeIfPresent([String].self, forKey: .regions) ?? []
        self.sessionVerified = try c.decodeIfPresent(Bool.self, forKey: .sessionVerified) ?? false
        self.authState = try c.decodeIfPresent(String.self, forKey: .authState)
        self.gracefulStop = try c.decodeIfPresent(Bool.self, forKey: .gracefulStop)
        self.accelerator = try c.decodeIfPresent(String.self, forKey: .accelerator)
        self.acceleratorFallback = try c.decodeIfPresent(String.self, forKey: .acceleratorFallback)
        self.bundleVerifyMs = try c.decodeIfPresent(Int64.self, forKey: .bundleVerifyMs)
        self.statePrepareMs = try c.decodeIfPresent(Int64.self, forKey: .statePrepareMs)
        self.guestBootMs = try c.decodeIfPresent(Int64.self, forKey: .guestBootMs)
    }

    public var isReady: Bool { phase == "ready" }
    public var isFailed: Bool { phase == "failed" }
    public var isStarting: Bool { phase == "starting" }
}

public struct LoginTokenDiagnostic: Codable, Sendable, Equatable {
    public var stage: String
    public var reason: String
    public var attempt: Int
    public var usedCache: Bool
    public var httpStatus: Int?

    public init(stage: String, reason: String, attempt: Int, usedCache: Bool, httpStatus: Int? = nil) {
        self.stage = stage
        self.reason = reason
        self.attempt = attempt
        self.usedCache = usedCache
        self.httpStatus = httpStatus
    }
}

public struct StageEvent: Codable, Sendable, Equatable, Identifiable {
    public var traceId: String
    public var seq: UInt64
    public var attempt: UInt64
    public var at: Int64
    public var stage: String
    public var outcome: String
    public var code: String?
    public var httpStatus: Int?
    public var appleErrorCode: String?
    public var exitCode: UInt8?
    public var exitSignal: UInt8?
    public var storeResponseType: UInt8?
    public var storeErrorCode: Int32?
    public var storeExternalErrorCode: Int64?
    public var storeProtocolErrorCode: Int64?
    public var storeAuthStatus: Int32?
    public var loginEvent: String?
    public var tokenDiagnostic: LoginTokenDiagnostic?

    public var id: String { "\(traceId)-\(seq)" }

    public init(
        traceId: String,
        seq: UInt64,
        attempt: UInt64,
        at: Int64,
        stage: String,
        outcome: String,
        code: String? = nil,
        httpStatus: Int? = nil,
        appleErrorCode: String? = nil,
        exitCode: UInt8? = nil,
        exitSignal: UInt8? = nil,
        storeResponseType: UInt8? = nil,
        storeErrorCode: Int32? = nil,
        storeExternalErrorCode: Int64? = nil,
        storeProtocolErrorCode: Int64? = nil,
        storeAuthStatus: Int32? = nil,
        loginEvent: String? = nil,
        tokenDiagnostic: LoginTokenDiagnostic? = nil
    ) {
        self.traceId = traceId
        self.seq = seq
        self.attempt = attempt
        self.at = at
        self.stage = stage
        self.outcome = outcome
        self.code = code
        self.httpStatus = httpStatus
        self.appleErrorCode = appleErrorCode
        self.exitCode = exitCode
        self.exitSignal = exitSignal
        self.storeResponseType = storeResponseType
        self.storeErrorCode = storeErrorCode
        self.storeExternalErrorCode = storeExternalErrorCode
        self.storeProtocolErrorCode = storeProtocolErrorCode
        self.storeAuthStatus = storeAuthStatus
        self.loginEvent = loginEvent
        self.tokenDiagnostic = tokenDiagnostic
    }
}

public struct AuthDiagnostics: Codable, Sendable, Equatable {
    public var events: [StageEvent]
    public var lastFailure: StageEvent?

    public init(events: [StageEvent] = [], lastFailure: StageEvent? = nil) {
        self.events = events
        self.lastFailure = lastFailure
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.events = try c.decodeIfPresent([StageEvent].self, forKey: .events) ?? []
        self.lastFailure = try c.decodeIfPresent(StageEvent.self, forKey: .lastFailure)
    }
}

public struct AuthSnapshot: Codable, Sendable, Equatable {
    public var state: String
    public var region: String?
    public var code: String?
    public var stage: String?
    public var diagnostics: AuthDiagnostics?

    public init(
        state: String = "checking",
        region: String? = nil,
        code: String? = nil,
        stage: String? = nil,
        diagnostics: AuthDiagnostics? = nil
    ) {
        self.state = state
        self.region = region
        self.code = code
        self.stage = stage
        self.diagnostics = diagnostics
    }

    public var isAuthenticated: Bool { state == "authenticated" }
    public var needsLogin: Bool { state == "needs_login" }
    public var needsTwoFactor: Bool { state == "needs_2fa" }
    public var needsInteraction: Bool { state == "needs_interaction" }
}

public struct NativeStateResponse: Codable, Sendable, Equatable {
    public var runtime: RuntimeState
    public var session: AuthSnapshot
    public var downloadDirectory: String
    public var native: Bool

    public init(
        runtime: RuntimeState,
        session: AuthSnapshot,
        downloadDirectory: String = "",
        native: Bool = true
    ) {
        self.runtime = runtime
        self.session = session
        self.downloadDirectory = downloadDirectory
        self.native = native
    }
}

public struct InteractionButton: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var role: Int
    public var enabled: Bool
    public var unsupported: Int

    public init(id: String, label: String, role: Int, enabled: Bool, unsupported: Int = 0) {
        self.id = id
        self.label = label
        self.role = role
        self.enabled = enabled
        self.unsupported = unsupported
    }
}

public struct InteractionField: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var type: Int
    public var required: Bool
    public var minBytes: Int
    public var maxBytes: Int
    public var digitsOnly: Bool

    public init(
        id: String,
        label: String,
        type: Int,
        required: Bool,
        minBytes: Int,
        maxBytes: Int,
        digitsOnly: Bool = false
    ) {
        self.id = id
        self.label = label
        self.type = type
        self.required = required
        self.minBytes = minBytes
        self.maxBytes = maxBytes
        self.digitsOnly = digitsOnly
    }
}

public struct AuthInteraction: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var scope: String?
    public var attemptId: String
    public var requestId: String
    public var expiresAfterMs: Int
    public var kind: Int
    public var unsupported: Int
    public var textTruncated: Bool
    public var title: String
    public var message: String
    public var buttons: [InteractionButton]
    public var fields: [InteractionField]

    public init(
        protocolVersion: Int = 1,
        scope: String? = nil,
        attemptId: String,
        requestId: String,
        expiresAfterMs: Int,
        kind: Int,
        unsupported: Int = 0,
        textTruncated: Bool = false,
        title: String,
        message: String,
        buttons: [InteractionButton] = [],
        fields: [InteractionField] = []
    ) {
        self.protocolVersion = protocolVersion
        self.scope = scope
        self.attemptId = attemptId
        self.requestId = requestId
        self.expiresAfterMs = expiresAfterMs
        self.kind = kind
        self.unsupported = unsupported
        self.textTruncated = textTruncated
        self.title = title
        self.message = message
        self.buttons = buttons
        self.fields = fields
    }
}

public struct InteractionFieldValue: Codable, Sendable, Equatable {
    public var fieldId: String
    public var value: String

    public init(fieldId: String, value: String) {
        self.fieldId = fieldId
        self.value = value
    }
}

public struct InteractionAnswer: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var scope: String?
    public var attemptId: String
    public var requestId: String
    public var disposition: Int
    public var buttonId: String?
    public var values: [InteractionValue]

    public init(
        protocolVersion: Int = 1,
        scope: String? = nil,
        attemptId: String,
        requestId: String,
        disposition: Int,
        buttonId: String? = nil,
        values: [InteractionValue] = []
    ) {
        self.protocolVersion = protocolVersion
        self.scope = scope
        self.attemptId = attemptId
        self.requestId = requestId
        self.disposition = disposition
        self.buttonId = buttonId
        self.values = values
    }
}

public typealias InteractionValue = InteractionFieldValue

public struct InteractionEnvelope: Codable, Sendable, Equatable {
    public var interaction: AuthInteraction?

    public init(interaction: AuthInteraction?) {
        self.interaction = interaction
    }
}

public struct ServiceAPIError: Error, Sendable, Equatable, LocalizedError {
    public var code: String
    public var message: String
    public var action: String?
    public var httpStatus: Int
    public var runtime: RuntimeState?

    public init(
        code: String,
        message: String,
        action: String? = nil,
        httpStatus: Int = 0,
        runtime: RuntimeState? = nil
    ) {
        self.code = code
        self.message = message
        self.action = action
        self.httpStatus = httpStatus
        self.runtime = runtime
    }

    public var errorDescription: String? {
        if let action, !action.isEmpty {
            return "\(message)（\(action)）"
        }
        return message
    }
}

public struct DownloadDirectoryResponse: Codable, Sendable, Equatable {
    public var downloadDirectory: String

    public init(downloadDirectory: String) {
        self.downloadDirectory = downloadDirectory
    }

    private enum CodingKeys: String, CodingKey {
        case directory
        case downloadDirectory
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.downloadDirectory = try c.decodeIfPresent(String.self, forKey: .directory)
            ?? c.decode(String.self, forKey: .downloadDirectory)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(downloadDirectory, forKey: .directory)
    }
}

public struct ProcessingResponse: Codable, Sendable, Equatable {
    public var jobs: [ProcessingJobMetric]?

    public init(jobs: [ProcessingJobMetric]? = nil) {
        self.jobs = jobs
    }
}

public struct ProcessingJobMetric: Codable, Sendable, Equatable {
    public var id: String?
    public var status: String?
    public var updatedAt: String?

    public init(id: String? = nil, status: String? = nil, updatedAt: String? = nil) {
        self.id = id
        self.status = status
        self.updatedAt = updatedAt
    }
}
