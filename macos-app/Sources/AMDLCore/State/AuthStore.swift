import Foundation
import Observation

public enum AccountFormatError: Error, Sendable, Equatable {
    case invalidPhone
}

public enum AccountInputHint: Sendable, Equatable {
    case empty
    case email
    case explicitInternational(String)
    case formattedPhone(String)
    case invalidPhone
    case plainText
}

@MainActor
@Observable
public final class AuthStore {
    public var snapshot: AuthSnapshot = AuthSnapshot(state: "checking")
    public var interaction: AuthInteraction?
    public var interactionExpiresAt: Date?
    public var isSubmitting: Bool = false
    public var inlineError: String?
    public var showLoginSheet: Bool = false
    public var defaultDialCode: String = "+86"
    public var lastAccountInput: String = ""

    public var onSignedOut: (@MainActor () -> Void)?

    private var client: (any AMDLClientProtocol)?
    private var interactionPollingTask: Task<Void, Never>?
    private var lastAnsweredInteractionKey: String = ""

    public init(client: (any AMDLClientProtocol)? = nil) {
        self.client = client
    }

    public func bind(client: any AMDLClientProtocol) {
        self.client = client
    }

    /// Detects whether raw input looks like a phone number (only digits / phone punctuation, no `@` or letters).
    public static func looksLikePhoneInput(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("@") else { return false }
        let compact = stripPhoneSeparators(value)
        guard !compact.isEmpty else { return false }
        return compact.range(of: #"^[+0-9]+$"#, options: .regularExpression) != nil
    }

    public static func hasExplicitInternationalPrefix(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("@") else { return false }
        let compact = stripPhoneSeparators(value)
        return compact.hasPrefix("+") || compact.hasPrefix("00")
    }

    /// Strict formatter matching `src/renderer/native-account-input.js` (`normalize`).
    public static func normalizeAccountInput(_ raw: String, dialCode: String = "+86") throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value.contains("@") {
            return value
        }
        let compact = stripPhoneSeparators(value)
        if compact.range(of: #"^[+0-9]+$"#, options: .regularExpression) == nil {
            if value.hasPrefix("+") { throw AccountFormatError.invalidPhone }
            return value
        }
        guard compact.range(of: #"^\+?[0-9]+$"#, options: .regularExpression) != nil else {
            throw AccountFormatError.invalidPhone
        }
        if compact.hasPrefix("+") {
            return try validateInternational(compact)
        }
        if compact.hasPrefix("00") {
            return try validateInternational("+" + String(compact.dropFirst(2)))
        }
        let cleanDial = dialCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanDial.range(of: #"^\+[1-9][0-9]{0,2}$"#, options: .regularExpression) != nil else {
            throw AccountFormatError.invalidPhone
        }
        let prefix = String(cleanDial.dropFirst())
        if let region = DialRegion.all.first(where: { $0.code == cleanDial }),
           region.domesticDigits > 0,
           compact.hasPrefix(prefix),
           compact.count == prefix.count + region.domesticDigits {
            return try validateInternational("+" + compact)
        }
        if compact.hasPrefix("0") {
            guard matchesDomesticMobile(compact: compact, dialCode: cleanDial) else {
                throw AccountFormatError.invalidPhone
            }
            return try validateInternational(cleanDial + String(compact.dropFirst()))
        }
        return try validateInternational(cleanDial + compact)
    }

    /// Non-throwing convenience kept for tests and callers expecting normalized string fallback.
    public static func formatAccountInput(_ raw: String, dialCode: String = "+86") -> String {
        (try? normalizeAccountInput(raw, dialCode: dialCode)) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func evaluateAccountHint(_ raw: String, dialCode: String) -> AccountInputHint {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return .empty }
        if value.contains("@") { return .email }
        if !looksLikePhoneInput(value) { return .plainText }
        do {
            let normalized = try normalizeAccountInput(value, dialCode: dialCode)
            if hasExplicitInternationalPrefix(value) {
                return .explicitInternational(normalized)
            }
            return .formattedPhone(normalized)
        } catch {
            return .invalidPhone
        }
    }

    private static func stripPhoneSeparators(_ value: String) -> String {
        let separators = CharacterSet(charactersIn: " \t().-")
        return value.unicodeScalars.filter { !separators.contains($0) }.map(String.init).joined()
    }

    private static func validateInternational(_ candidate: String) throws -> String {
        guard candidate.range(of: #"^\+[1-9][0-9]{5,14}$"#, options: .regularExpression) != nil else {
            throw AccountFormatError.invalidPhone
        }
        return candidate
    }

    private static func matchesDomesticMobile(compact: String, dialCode: String) -> Bool {
        let pattern: String?
        switch dialCode {
        case "+44": pattern = #"^07[1-57-9][0-9]{8}$"#
        case "+61": pattern = #"^04[0-9]{8}$"#
        case "+81": pattern = #"^0[789]0[0-9]{8}$"#
        case "+33": pattern = #"^0(?:6(?:[1246-8][0-9]|0[1-9]|3[0-8]|5[0-26-9]|9[589])|7[3-8][0-9])[0-9]{6}$"#
        default: pattern = nil
        }
        guard let pattern else { return false }
        return compact.range(of: pattern, options: .regularExpression) != nil
    }

    private static func interactionKey(_ q: AuthInteraction?) -> String {
        guard let q else { return "" }
        return "\(q.scope ?? ""):\(q.attemptId):\(q.requestId)"
    }

    public func updateSnapshot(_ next: AuthSnapshot) {
        snapshot = next
        if next.isAuthenticated {
            interaction = nil
            interactionExpiresAt = nil
            lastAnsweredInteractionKey = ""
            inlineError = nil
            showLoginSheet = false
            stopInteractionPolling()
        } else {
            if let mappedError = AuthLocalization.errorMessage(from: next), !mappedError.isEmpty {
                inlineError = mappedError
            }
            if next.needsInteraction {
                if interactionPollingTask == nil {
                    Task { await refreshInteraction() }
                }
            } else if next.state != "authenticating" {
                interaction = nil
                interactionExpiresAt = nil
            }
        }
    }

    public func startInteractionPolling() {
        interactionPollingTask?.cancel()
        interactionPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollLoginStateAndInteraction()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    public func stopInteractionPolling() {
        interactionPollingTask?.cancel()
        interactionPollingTask = nil
    }

    private func pollLoginStateAndInteraction() async {
        guard let client, showLoginSheet else { return }
        if let stateResp = try? await client.getState() {
            updateSnapshot(stateResp.session)
        }
        guard !Task.isCancelled, showLoginSheet, !snapshot.isAuthenticated else { return }
        await refreshInteraction()
    }

    public func login(account: String, password: String, dialCode: String? = nil) async {
        guard let client else { return }
        let formatted: String
        do {
            formatted = try Self.normalizeAccountInput(account, dialCode: dialCode ?? defaultDialCode)
        } catch {
            inlineError = AuthLocalization.errorMessage(for: ServiceAPIError(code: "native_phone_invalid", message: "native_phone_invalid"))
            return
        }
        guard !formatted.isEmpty, !password.isEmpty else {
            inlineError = "请输入 Apple 账户和密码。"
            return
        }
        lastAccountInput = formatted
        lastAnsweredInteractionKey = ""
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            let next = try await client.login(email: formatted, password: password)
            updateSnapshot(next)
            if next.needsTwoFactor || next.needsInteraction {
                showLoginSheet = true
            }
        } catch {
            inlineError = AuthLocalization.errorMessage(for: error)
        }
    }

    public func submitCode(_ code: String) async {
        guard let client else { return }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count == 6, cleaned.allSatisfy(\.isNumber) else {
            inlineError = "请输入 6 位数字验证码。"
            return
        }
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            let next = try await client.submitTwoFactor(code: cleaned)
            updateSnapshot(next)
        } catch {
            inlineError = AuthLocalization.errorMessage(for: error)
        }
    }

    public func refreshInteraction() async {
        guard let client else { return }
        do {
            let current = try await client.getInteraction()
            guard let current else {
                if interaction != nil {
                    interaction = nil
                    interactionExpiresAt = nil
                }
                return
            }
            let key = Self.interactionKey(current)
            if key == lastAnsweredInteractionKey {
                if interaction != nil {
                    interaction = nil
                    interactionExpiresAt = nil
                }
                return
            }
            if key != Self.interactionKey(interaction) {
                interaction = current
                interactionExpiresAt = Date().addingTimeInterval(Double(current.expiresAfterMs) / 1000.0)
            }
        } catch {
            if interaction != nil {
                interaction = nil
                interactionExpiresAt = nil
            }
        }
    }

    public func answerInteraction(_ answer: InteractionAnswer) async {
        guard let client else { return }
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            try await client.answerInteraction(answer)
            lastAnsweredInteractionKey = "\(answer.scope ?? ""):\(answer.attemptId):\(answer.requestId)"
            interaction = nil
            interactionExpiresAt = nil
            if let stateResp = try? await client.getState() {
                updateSnapshot(stateResp.session)
            }
        } catch {
            inlineError = "此验证提示可能已过期或已处理，请等待最新提示或重新登录。"
        }
    }

    public func cancelLogin() async {
        guard let client else {
            showLoginSheet = false
            return
        }
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            let next = try await client.cancelLogin()
            interaction = nil
            interactionExpiresAt = nil
            lastAnsweredInteractionKey = ""
            updateSnapshot(next)
            showLoginSheet = false
        } catch {
            inlineError = AuthLocalization.errorMessage(for: error)
        }
    }

    public func recheck() async {
        guard let client else { return }
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            let next = try await client.recheck()
            updateSnapshot(next)
        } catch {
            inlineError = AuthLocalization.errorMessage(for: error)
        }
    }

    public func signOut() async {
        guard let client else { return }
        isSubmitting = true
        inlineError = nil
        defer { isSubmitting = false }
        do {
            let next = try await client.signOut()
            interaction = nil
            interactionExpiresAt = nil
            lastAnsweredInteractionKey = ""
            updateSnapshot(next)
            onSignedOut?()
        } catch {
            inlineError = AuthLocalization.errorMessage(for: error)
        }
    }
}
