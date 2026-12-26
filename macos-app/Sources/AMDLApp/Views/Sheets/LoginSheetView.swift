import AMDLCore
import SwiftUI

public struct LoginSheetView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: LoginFocusField?

    let auth: AuthStore

    @ViewState private var dialSelection: String = "+86"
    @ViewState private var customDialCode: String = ""
    @ViewState private var account: String = ""
    @ViewState private var password: String = ""
    @ViewState private var twoFactorCode: String = ""
    @ViewState private var remainingSeconds: Int = 0

    private enum LoginFocusField: Hashable {
        case account
        case customDial
        case password
        case twoFactor
    }

    public init(auth: AuthStore) {
        self.auth = auth
    }

    private var activeDialCode: String {
        dialSelection == "other" ? customDialCode.trimmingCharacters(in: .whitespacesAndNewlines) : dialSelection
    }

    private var showsPhoneControls: Bool {
        AuthStore.looksLikePhoneInput(account)
    }

    private var hasExplicitDial: Bool {
        AuthStore.hasExplicitInternationalPrefix(account)
    }

    private var accountHint: AccountInputHint {
        AuthStore.evaluateAccountHint(account, dialCode: activeDialCode)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            headerSection

            if let errorMessage = auth.inlineError, !errorMessage.isEmpty {
                InlineFeedbackBanner(
                    message: errorMessage,
                    isError: true,
                    onDismiss: { auth.inlineError = nil }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            contentForState
                .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: auth.snapshot.state)
                .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: auth.interaction?.requestId)
        }
        .padding(28)
        .frame(width: 480)
        .background(AMDLTheme.canvas(for: colorScheme))
        .onAppear {
            if account.isEmpty && !auth.lastAccountInput.isEmpty {
                account = auth.lastAccountInput
            }
            if DialRegion.all.contains(where: { $0.code == auth.defaultDialCode }) {
                dialSelection = auth.defaultDialCode
            } else {
                dialSelection = "other"
                customDialCode = auth.defaultDialCode
            }
            auth.startInteractionPolling()
            focusedField = auth.snapshot.needsTwoFactor ? .twoFactor : .account
        }
        .onDisappear {
            auth.stopInteractionPolling()
            password = ""
            twoFactorCode = ""
        }
        .onChange(of: auth.snapshot.isAuthenticated) { _, isAuth in
            if isAuth { dismiss() }
        }
        .onChange(of: auth.snapshot.state) { _, newState in
            if newState == "needs_2fa" {
                twoFactorCode = ""
                focusedField = .twoFactor
            } else if newState == "needs_login" {
                password = ""
                focusedField = .account
            }
        }
        .onChange(of: auth.interaction?.requestId) { _, _ in
            updateRemainingSeconds()
        }
        .task {
            while !Task.isCancelled {
                updateRemainingSeconds()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AMDLTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.18 : 0.12))
                    .frame(width: 46, height: 46)
                Image(systemName: headerSymbol)
                    .font(AMDLTheme.iconLarge)
                    .foregroundStyle(AMDLTheme.accent(for: colorScheme))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(AMDLTheme.fontTitle2)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                Text(headerSubtitle)
                    .font(AMDLTheme.fontFootnote)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var contentForState: some View {
        if let interaction = auth.interaction {
            LoginInteractionSectionView(
                auth: auth,
                interaction: interaction,
                account: $account,
                dialSelection: $dialSelection,
                customDialCode: $customDialCode,
                activeDialCode: activeDialCode,
                remainingSeconds: remainingSeconds
            )
        } else {
            switch auth.snapshot.state {
            case "authenticating", "checking":
                authenticatingSection
            case "needs_2fa":
                twoFactorSection
            default:
                credentialsSection
            }
        }
    }

    private var credentialsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Apple 账户")
                    .font(AMDLTheme.fontCaptionSemibold)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))

                TextField("邮箱地址或手机号", text: $account)
                    .textFieldStyle(.plain)
                    .font(AMDLTheme.fontBody)
                    .focused($focusedField, equals: .account)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .amdlFieldChrome(isFocused: focusedField == .account, cornerRadius: 11)
                    .onSubmit { focusedField = .password }

                if showsPhoneControls {
                    phoneDialControls
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                accountHintLine
            }
            .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: showsPhoneControls)
            .animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: dialSelection)

            VStack(alignment: .leading, spacing: 6) {
                Text("密码")
                    .font(AMDLTheme.fontCaptionSemibold)
                    .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))

                SecureField("输入 Apple 账户密码", text: $password)
                    .textFieldStyle(.plain)
                    .font(AMDLTheme.fontBody)
                    .focused($focusedField, equals: .password)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .amdlFieldChrome(isFocused: focusedField == .password, cornerRadius: 11)
                    .onSubmit { submitCredentials() }
            }

            HStack(spacing: 10) {
                Button("重新验证会话") {
                    Task { await auth.recheck() }
                }
                .buttonStyle(InlineTextButtonStyle())
                .disabled(auth.isSubmitting)

                Spacer()

                Button("取消") {
                    Task {
                        await auth.cancelLogin()
                        dismiss()
                    }
                }
                .buttonStyle(QuietSecondaryButtonStyle())

                Button("登录") {
                    submitCredentials()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(
                    auth.isSubmitting
                        || account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || password.isEmpty
                        || accountHint == .invalidPhone
                )
            }
            .padding(.top, 6)
        }
    }

    private var phoneDialControls: some View {
        HStack(spacing: 10) {
            Text("国家/地区区号")
                .font(AMDLTheme.fontCaption)
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))

            Picker("国家/地区区号", selection: $dialSelection) {
                ForEach(DialRegion.all, id: \.code) { region in
                    Text(region.displayTitle).tag(region.code)
                }
                Text("其他国家 / 地区").tag("other")
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .disabled(hasExplicitDial)

            if dialSelection == "other" && !hasExplicitDial {
                TextField("+49", text: $customDialCode)
                    .textFieldStyle(.plain)
                    .font(AMDLTheme.fontMono)
                    .focused($focusedField, equals: .customDial)
                    .padding(.horizontal, 10)
                    .frame(width: 78, height: 34)
                    .amdlFieldChrome(isFocused: focusedField == .customDial, cornerRadius: 9)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var accountHintLine: some View {
        switch accountHint {
        case .empty, .plainText:
            Text("支持邮箱或手机号登录；输入手机号时会自动显示国家/地区区号。")
                .font(AMDLTheme.fontMicro)
                .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
        case .email:
            Text("邮箱地址保持原样，无需添加国家区号。")
                .font(AMDLTheme.fontMicro)
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
        case .explicitInternational(let formatted):
            Text("已包含国际区号（\(formatted)），不会重复添加。")
                .font(AMDLTheme.fontMicro)
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
        case .formattedPhone(let formatted):
            Text("将使用 \(formatted) 登录")
                .font(AMDLTheme.fontMicro)
                .foregroundStyle(AMDLTheme.accent(for: colorScheme))
        case .invalidPhone:
            Text("请填写完整手机号或国际号码（如 +8613800138000）。")
                .font(AMDLTheme.fontMicro)
                .foregroundStyle(AMDLTheme.danger(for: colorScheme))
        }
    }

    private var authenticatingSection: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                ProgressView()
                    .controlSize(.regular)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AuthLocalization.stageMessage(for: auth.snapshot.stage))
                        .font(AMDLTheme.fontBodyMedium)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                    Text("若受信任设备弹出登录确认，请点击「允许」后返回此窗口。")
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .quietSurfaceCard(cornerRadius: AMDLTheme.radiusCard)

            HStack {
                Spacer()
                Button("取消登录") {
                    Task {
                        await auth.cancelLogin()
                        dismiss()
                    }
                }
                .buttonStyle(QuietSecondaryButtonStyle())
            }
        }
    }

    private var twoFactorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("输入 6 位数字验证码", text: Binding(
                get: { twoFactorCode },
                set: { twoFactorCode = String($0.filter(\.isNumber).prefix(6)) }
            ))
            .textFieldStyle(.plain)
            .font(AMDLTheme.fontTitle2)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .focused($focusedField, equals: .twoFactor)
            .padding(.horizontal, 14)
            .frame(height: 50)
            .amdlFieldChrome(isFocused: focusedField == .twoFactor, cornerRadius: 12)
            .onSubmit { submitTwoFactor() }

            Text("在受信任的 iPhone、iPad 或 Mac 上批准登录后，输入显示的 6 位验证码。")
                .font(AMDLTheme.fontCaption)
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))

            HStack(spacing: 10) {
                Spacer()
                Button("取消登录") {
                    Task {
                        await auth.cancelLogin()
                        dismiss()
                    }
                }
                .buttonStyle(QuietSecondaryButtonStyle())

                Button("验证") {
                    submitTwoFactor()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(auth.isSubmitting || twoFactorCode.count != 6)
            }
            .padding(.top, 4)
        }
    }

    private var headerSymbol: String {
        if let q = auth.interaction { return q.kind == 5 ? "lock.shield" : "person.crop.circle.badge.checkmark" }
        if auth.snapshot.state == "needs_2fa" { return "lock.shield" }
        if auth.snapshot.state == "authenticating" || auth.snapshot.state == "checking" { return "person.crop.circle.badge.clock" }
        return "music.note"
    }

    private var headerTitle: String {
        if let q = auth.interaction { return AuthLocalization.present(interaction: q).title }
        switch auth.snapshot.state {
        case "authenticating": return "正在登录 Apple 账户"
        case "checking": return "正在验证会话"
        case "needs_2fa": return "双重认证"
        case "unverified": return "会话待验证"
        default: return "登录 Apple Music"
        }
    }

    private var headerSubtitle: String {
        auth.interaction != nil
            ? "请按 Apple 安全验证提示完成当前步骤"
            : AuthLocalization.stateMessage(for: auth.snapshot.state, stage: auth.snapshot.stage)
    }

    private func updateRemainingSeconds() {
        remainingSeconds = auth.interactionExpiresAt.map { max(0, Int(ceil($0.timeIntervalSinceNow))) } ?? 0
    }

    private func submitCredentials() {
        auth.defaultDialCode = activeDialCode.isEmpty ? "+86" : activeDialCode
        let pass = password
        password = ""
        Task { await auth.login(account: account, password: pass, dialCode: auth.defaultDialCode) }
    }

    private func submitTwoFactor() {
        let code = twoFactorCode
        twoFactorCode = ""
        Task { await auth.submitCode(code) }
    }
}
