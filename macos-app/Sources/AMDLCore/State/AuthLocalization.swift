import Foundation

public struct DialRegion: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let code: String
    public let domesticDigits: Int

    public var displayTitle: String { "\(name) \(code)" }

    public static let all: [DialRegion] = [
        DialRegion(id: "+86", name: "中国大陆", code: "+86", domesticDigits: 11),
        DialRegion(id: "+852", name: "中国香港", code: "+852", domesticDigits: 8),
        DialRegion(id: "+853", name: "中国澳门", code: "+853", domesticDigits: 8),
        DialRegion(id: "+886", name: "中国台湾", code: "+886", domesticDigits: 9),
        DialRegion(id: "+65", name: "新加坡", code: "+65", domesticDigits: 8),
        DialRegion(id: "+1", name: "美国 / 加拿大", code: "+1", domesticDigits: 10),
        DialRegion(id: "+44", name: "英国", code: "+44", domesticDigits: 10),
        DialRegion(id: "+61", name: "澳大利亚", code: "+61", domesticDigits: 9),
        DialRegion(id: "+81", name: "日本", code: "+81", domesticDigits: 10),
        DialRegion(id: "+82", name: "韩国", code: "+82", domesticDigits: 10),
        DialRegion(id: "+91", name: "印度", code: "+91", domesticDigits: 10),
        DialRegion(id: "+49", name: "德国", code: "+49", domesticDigits: 0),
        DialRegion(id: "+33", name: "法国", code: "+33", domesticDigits: 9)
    ]
}

public struct LocalizedInteractionPresentation: Sendable, Equatable {
    public let title: String
    public let message: String
    public let note: String
    public let unsupported: Bool
    public let original: String
    public let showOriginal: Bool
}

public enum AuthLocalization {
    public static func stateMessage(for state: String, stage: String?) -> String {
        if state == "authenticating" || state == "checking" {
            if let stage, let mapped = stageMessages[stage] {
                return mapped
            }
        }
        return stateMessages[state] ?? "本机服务暂不可用，请重试"
    }

    public static func stageMessage(for stage: String?) -> String {
        guard let stage, !stage.isEmpty else { return "正在处理登录，请稍候…" }
        return stageMessages[stage] ?? "正在验证 Apple 账户…"
    }

    public static func errorMessage(from snapshot: AuthSnapshot) -> String? {
        if snapshot.state == "runtime_unavailable" {
            if let code = snapshot.code, let msg = runtimeErrors[code] { return msg }
            return nil
        }
        guard snapshot.state == "needs_login" || snapshot.state == "unverified" else {
            return nil
        }
        let lastFailure = snapshot.diagnostics?.lastFailure
        let currentCode = snapshot.code
        let genericWrappers: Set<String> = [
            "native_gsa_provider_unavailable",
            "native_login_failed",
            "native_session_unverified",
            "native_auth_required"
        ]
        let leafIsCurrent = lastFailure != nil
            && lastFailure?.stage == snapshot.stage
            && currentCode != nil
            && genericWrappers.contains(currentCode!)
        let resolvedCode = leafIsCurrent ? lastFailure?.code : (currentCode ?? lastFailure?.code)

        if resolvedCode == "native_login_token_cache_failed",
           snapshot.state == "needs_login",
           snapshot.stage == "device_login",
           lastFailure?.stage == "device_login",
           let detail = lastFailure?.tokenDiagnostic,
           let tokenMsg = tokenFailureMessage(detail), !tokenMsg.isEmpty {
            return tokenMsg
        }
        if let resolvedCode, let mapped = errorMessages[resolvedCode] {
            return mapped
        }
        return nil
    }

    public static func errorMessage(for error: Error) -> String {
        if let apiError = error as? ServiceAPIError {
            if apiError.code == "native_runtime_isolated" {
                return "当前资源包仅供离线验证，不能登录。"
            }
            if let mapped = errorMessages[apiError.code] ?? runtimeErrors[apiError.code] {
                return mapped
            }
            if !apiError.message.isEmpty, apiError.message.range(of: #"^[a-z0-9_]+$"#, options: .regularExpression) == nil {
                return apiError.message
            }
        }
        let text = error.localizedDescription
        if text.contains("native_runtime_isolated") {
            return "当前资源包仅供离线验证，不能登录。"
        }
        for (code, message) in errorMessages where text.contains(code) {
            return message
        }
        for (code, message) in runtimeErrors where text.contains(code) {
            return message
        }
        return "暂未完成登录，请检查账户信息或网络状态后重试。"
    }

    public static func present(interaction: AuthInteraction) -> LocalizedInteractionPresentation {
        let unsupported = interaction.kind == 6
            || interaction.unsupported != 0
            || interaction.fields.contains(where: { $0.type == 6 })
        let title: String
        if unsupported {
            title = "暂不支持此验证步骤"
        } else {
            switch interaction.kind {
            case 1: title = "选择登录方式"
            case 2: title = "Apple 账户验证未通过"
            case 3: title = "Apple 账户验证"
            case 4: title = "确认账户信息"
            case 5: title = "输入设备验证码"
            default: title = "Apple 账户验证"
            }
        }

        let sources = [interaction.title, interaction.message].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var seen = Set<String>()
        var translatedLines: [String] = []
        for s in sources {
            let t = translatePhrase(s)
            if !t.isEmpty && seen.insert(t).inserted {
                translatedLines.append(t)
            }
        }
        let message = translatedLines.joined(separator: "\n")
        let note: String
        if unsupported {
            note = "此步骤暂不支持在原生窗口完成，不会自动打开外部链接。"
        } else if interaction.kind == 2 {
            note = "Apple 拒绝了本次认证；请核对账户与密码，或按提示重新输入。"
        } else if interaction.kind == 5 {
            note = "请在受信任设备上点击「允许」，然后输入显示的 6 位验证码。"
        } else if interaction.textTruncated {
            note = "提示内容较长，已截断显示。"
        } else {
            note = ""
        }
        let original = sources.joined(separator: "\n")
        let showOriginal = sources.contains { translatePhrase($0) != $0 }
        return LocalizedInteractionPresentation(
            title: title,
            message: message,
            note: note,
            unsupported: unsupported,
            original: original,
            showOriginal: showOriginal
        )
    }

    public static func buttonLabel(for button: InteractionButton, in interaction: AuthInteraction) -> String {
        switch button.role {
        case 3: return "取消登录"
        case 4: return "重新输入"
        case 2: return interaction.kind == 5 ? "验证" : "继续"
        default:
            let translated = translatePhrase(button.label)
            return translated.isEmpty ? "继续" : translated
        }
    }

    public static func fieldLabel(for field: InteractionField) -> String {
        switch field.type {
        case 2: return "密码"
        case 3, 7: return "Apple 账户"
        case 5: return "验证码"
        default:
            let translated = translatePhrase(field.label)
            return translated.isEmpty ? "输入内容" : translated
        }
    }

    public static func translatePhrase(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let normalized = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
        return phraseTranslations[normalized] ?? trimmed
    }

    private static func tokenFailureMessage(_ detail: LoginTokenDiagnostic) -> String? {
        var cause = ""
        if detail.stage == "storefront" && detail.reason == "storefront_fetch_failed" {
            cause = "未能获取 Apple 账号的商店地区"
        } else if detail.stage == "developer_token" && detail.reason == "developer_token_fetch_failed" {
            cause = "未能获取 Music 开发者令牌"
        } else if detail.stage == "music_user_token" && detail.reason == "music_user_token_fetch_failed" {
            cause = "未能获取 Music User Token"
        } else if detail.stage == "music_token_fallback" && ["cache_read_failed", "cache_invalid"].contains(detail.reason) {
            cause = "未能获取 Music User Token，且本地缓存不可用"
        } else {
            let names: [String: String] = [
                "storefront_file": "商店地区缓存",
                "developer_token_file": "开发者令牌缓存",
                "music_token_file": "Music User Token 缓存",
                "token_cache_json": "Music 会话缓存"
            ]
            if let name = names[detail.stage] {
                switch detail.reason {
                case "cache_read_failed": cause = "无法读取\(name)"
                case "cache_invalid": cause = "\(name)为空或无效"
                case "cache_write_failed": cause = "无法写入\(name)"
                case "cache_replace_failed": cause = "无法替换\(name)文件"
                default: break
                }
            }
        }
        guard !cause.isEmpty else { return nil }
        let statusSuffix: String
        if let code = detail.httpStatus, (400...599).contains(code) {
            statusSuffix = "（HTTP \(code)）"
        } else {
            statusSuffix = ""
        }
        return "账号认证后，\(cause)\(statusSuffix)。请导出诊断日志排查。"
    }

    private static let stateMessages: [String: String] = [
        "checking": "正在恢复并验证已有会话…",
        "needs_login": "使用 Apple 账户继续",
        "authenticating": "正在登录，请稍候…",
        "needs_2fa": "请输入本次登录的 6 位验证码",
        "needs_interaction": "请完成下方 Apple 账户验证提示",
        "authenticated": "登录成功",
        "unverified": "暂时无法验证已有会话，请先重试",
        "runtime_unavailable": "本机服务暂不可用，请重试"
    ]

    private static let stageMessages: [String: String] = [
        "restore_session": "正在恢复已有会话…",
        "login_start": "正在初始化登录…",
        "stop_lite": "正在重置旧会话…",
        "device_login": "正在验证 Apple 账户…",
        "device_code": "正在验证设备验证码…",
        "music_service_start": "正在启动 Music 服务…",
        "music_tokens": "正在获取 Music 会话…",
        "music_storefront": "正在校验账号地区与权限…",
        "login_complete": "登录完成，正在载入资料库…",
        "desktop_login_submit": "正在提交登录请求…",
        "desktop_code": "正在提交验证码…",
        "desktop_recheck": "正在重新验证会话…"
    ]

    private static let phraseTranslations: [String: String] = [
        "check the account information you entered and try again.": "请检查输入的 Apple 账户信息，然后重新输入。",
        "check the account information you entered and try again": "请检查输入的 Apple 账户信息，然后重新输入。",
        "your apple id or password was incorrect.": "Apple 账户或密码不正确，请检查后重试。",
        "your apple account or password was incorrect.": "Apple 账户或密码不正确，请检查后重试。",
        "sign in": "登录 Apple 账户",
        "sign in to apple music": "登录 Apple Music",
        "sign in to itunes store": "登录 Apple 账户",
        "use existing apple id": "使用现有 Apple 账户",
        "use existing apple account": "使用现有 Apple 账户",
        "use existing account": "使用现有账户",
        "create new apple id": "创建新 Apple 账户",
        "create new apple account": "创建新 Apple 账户",
        "verification code": "验证码",
        "enter verification code": "输入验证码",
        "apple id verification code": "Apple 账户验证码",
        "apple account verification code": "Apple 账户验证码",
        "a message with a verification code has been sent to your other devices running ios 9 or later or os x el capitan or later. enter the code to continue.": "验证码已发送至你的其他受信任 Apple 设备，请输入 6 位验证码以继续。",
        "ok": "好",
        "cancel": "取消",
        "continue": "继续",
        "try again": "重试",
        "not now": "暂不",
        "allow": "允许",
        "don't allow": "不允许"
    ]

    private static let runtimeErrors: [String: String] = [
        "native_service_version_mismatch": "界面与本机服务版本不一致，请用同一安装包重新安装。",
        "native_service_timeout": "本机服务初始化超时，请导出诊断后重试。",
        "native_service_closed": "本机服务已退出，请导出诊断后重试。",
        "native_service_unavailable": "无法启动本机服务，请检查安装包是否完整。",
        "native_bundle_missing": "运行组件缺失，请重新安装完整应用包。",
        "native_bundle_invalid": "运行组件结构无效，请重新安装。",
        "native_bundle_identity_mismatch": "运行组件完整性校验失败，请导出诊断日志。",
        "native_guest_not_ready": "虚拟机运行组件启动超时，请重试。",
        "native_guest_exited": "虚拟机运行组件意外退出，请导出诊断后重试。",
        "native_port_in_use": "本地端口被占用，请重试启动本机服务。",
        "native_api_connection_failed": "无法连接本机服务，请重试。",
        "native_api_timeout": "本机服务响应超时，请稍后重试。"
    ]

    private static let errorMessages: [String: String] = [
        "native_login_failed": "登录未完成，请核对账户信息或导出诊断后重试。",
        "native_auth_cancelled": "本次登录已取消。",
        "native_auth_required": "请先登录 Apple 账户。",
        "native_session_unverified": "暂时无法确认 Music 会话，请点击「重新验证会话」。",
        "native_auth_busy": "正在处理上一次登录请求，请稍候。",
        "native_auth_input_invalid": "账户或密码格式不正确，请检查后重试。",
        "native_phone_invalid": "手机号格式不正确，请填写完整国际号码（例如 +8613800138000 或 +14155550100）。",
        "native_login_process_start_failed": "原生登录组件无法启动，请导出诊断日志。",
        "native_login_process_exited": "原生登录组件异常退出，请重试或导出诊断日志。",
        "native_login_process_signalled": "原生登录组件被中止，请重试。",
        "native_login_protocol_failed": "原生登录组件通信失败，请重试。",
        "native_login_process_timeout": "登录等待超时，请重新登录。",
        "native_login_store_no_response": "未收到 Apple 账号验证响应，请检查网络后重试。",
        "native_login_store_response_failed": "Apple 账号验证未通过，请核对账号密码后重试（也可能是风控或地区限制）。",
        "native_login_store_bridge_failed": "原生账号验证组件初始化失败，请导出诊断日志。",
        "native_login_input_invalid": "Apple 登录组件未接受本次输入，请检查账户格式。",
        "native_login_interaction_timeout": "验证提示已超时，请重新登录。",
        "native_login_interaction_unavailable": "验证交互通道暂不可用，请重新登录。",
        "native_login_interaction_unsupported": "Apple 要求的此验证步骤暂不支持在原生窗口完成。",
        "native_login_internal_error": "原生认证组件发生异常，请导出诊断日志。",
        "native_login_token_cache_failed": "账号认证完成，但获取或保存 Music 会话失败，请导出诊断日志。",
        "native_music_developer_rejected": "目录授权被拒绝（401），请重新验证会话。",
        "native_music_user_rejected": "Music 用户会话被拒绝（403），请重新登录。",
        "native_music_rate_limited": "请求过于频繁（429），请稍后再试。",
        "native_music_upstream_failed": "Apple Music 服务暂不可用，请稍后重试。",
        "native_music_http_failed": "Music 会话校验请求被拒绝，请稍后重试。",
        "native_music_response_invalid": "Music 会话响应格式异常，请稍后重试。",
        "native_network_dns_failed": "无法解析 Apple 服务地址，请检查网络或代理设置后重试。",
        "native_network_timeout": "连接 Apple 服务超时，请检查网络后重试。",
        "native_tls_certificate_invalid": "TLS 证书校验失败，请检查网络代理配置。",
        "native_network_connection_failed": "无法连接 Apple Music 服务，请检查网络后重试。",
        "native_code_rejected": "验证码格式无效，请输入 6 位数字验证码。"
    ]
}
