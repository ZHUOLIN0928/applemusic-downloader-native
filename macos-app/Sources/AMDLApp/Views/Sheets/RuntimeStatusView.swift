import AppKit
import SwiftUI
import AMDLCore

public struct RuntimeStatusView: View {
    @Environment(\.colorScheme) private var colorScheme

    let store: AppStore

    @ViewState private var localFeedback: String?
    @ViewState private var isExportError: Bool = false
    @ViewState private var isRetrying: Bool = false

    public init(store: AppStore) {
        self.store = store
    }

    private var runtime: RuntimeState { store.runtimeState }

    private var isStarting: Bool {
        store.isBooting || runtime.isStarting
    }

    public var body: some View {
        VStack(spacing: 18) {
            Spacer()

            VStack(spacing: 14) {
                if isStarting {
                    ProgressView()
                        .controlSize(.large)
                } else {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                        .font(AMDLTheme.iconHero)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }

                Text(statusTitle)
                    .font(AMDLTheme.fontTitle2)
                    .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))

                if let stage = runtime.stage, !stage.isEmpty {
                    Text(stage)
                        .font(AMDLTheme.fontFootnote)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                }

                if let machineInfo {
                    Text(machineInfo)
                        .font(AMDLTheme.fontMono)
                        .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                }

                if let bannerMessage {
                    InlineFeedbackBanner(
                        message: bannerMessage,
                        isError: isBannerError,
                        onDismiss: localFeedback != nil ? { localFeedback = nil } : nil
                    )
                    .frame(maxWidth: 440)
                }

                if !isStarting {
                    Text("请确认本地运行环境已就绪，或导出诊断日志排查。")
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }

                HStack(spacing: 10) {
                    Button {
                        retry()
                    } label: {
                        HStack(spacing: 6) {
                            if isRetrying {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(Color.white)
                            }
                            Text("重试启动")
                        }
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(isRetrying || isStarting)

                    Button("导出诊断日志") {
                        exportDiagnostics()
                    }
                    .buttonStyle(QuietSecondaryButtonStyle())
                }
                .padding(.top, 4)
            }
            .padding(28)
            .quietSurfaceCard(cornerRadius: AMDLTheme.radiusPanel)
            .frame(maxWidth: 520)

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AMDLTheme.canvas(for: colorScheme))
    }

    private var statusTitle: String {
        if isStarting {
            return "正在启动核心服务"
        }
        if runtime.isFailed {
            return "运行环境启动失败"
        }
        return "核心服务暂不可用"
    }

    private var machineInfo: String? {
        var parts: [String] = []
        if let machine = runtime.guestMachine, !machine.isEmpty {
            parts.append(machine)
        }
        if let accel = runtime.accelerator, !accel.isEmpty {
            parts.append(accel)
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    private var bannerMessage: String? {
        if let localFeedback, !localFeedback.isEmpty {
            return localFeedback
        }
        if let serviceError = store.serviceError, !serviceError.isEmpty {
            return serviceError
        }
        if let code = runtime.code, !code.isEmpty {
            return "错误代码：\(code)"
        }
        return nil
    }

    private var isBannerError: Bool {
        if localFeedback != nil {
            return isExportError
        }
        return true
    }

    private func retry() {
        isRetrying = true
        localFeedback = nil
        Task {
            defer { isRetrying = false }
            await store.retryRuntime()
        }
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "amdl-diagnostics.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        Task {
            do {
                try await store.exportDiagnostics(to: destination)
                isExportError = false
                localFeedback = "诊断信息已导出"
            } catch {
                isExportError = true
                localFeedback = error.localizedDescription
            }
        }
    }
}
