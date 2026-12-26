import AMDLCore
import SwiftUI

struct LoginInteractionSectionView: View {
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focusedFieldId: String?
    let auth: AuthStore
    let interaction: AuthInteraction
    @Binding var account: String
    @Binding var dialSelection: String
    @Binding var customDialCode: String
    let activeDialCode: String
    let remainingSeconds: Int

    @ViewState private var interactionValues: [String: String] = [:]
    @ViewState private var showOriginalPrompt: Bool = false

    var body: some View {
        let presentation = AuthLocalization.present(interaction: interaction)
        let hasCancelButton = interaction.buttons.contains { $0.role == 3 && $0.enabled && $0.unsupported == 0 }

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if !presentation.message.isEmpty {
                    Text(presentation.message)
                        .font(AMDLTheme.fontBody)
                        .foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !presentation.note.isEmpty {
                    Text(presentation.note)
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if presentation.showOriginal {
                    DisclosureGroup("查看 Apple 原始英文提示", isExpanded: $showOriginalPrompt) {
                        Text(presentation.original)
                            .font(AMDLTheme.fontMono)
                            .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .font(AMDLTheme.fontCaption)
                }
            }
            .padding(14)
            .quietSurfaceCard(cornerRadius: AMDLTheme.radiusControl)

            if !presentation.unsupported {
                ForEach(interaction.fields) { field in
                    interactionFieldView(field)
                }
            }

            HStack(spacing: 10) {
                if remainingSeconds > 0 {
                    Text("请在 \(remainingSeconds) 秒内完成")
                        .font(AMDLTheme.fontCaption)
                        .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                        .monospacedDigit()
                }

                Spacer()

                if presentation.unsupported || !hasCancelButton {
                    Button(presentation.unsupported ? "关闭提示" : "取消登录") {
                        dismissInteraction(unsupported: presentation.unsupported)
                    }
                    .buttonStyle(QuietSecondaryButtonStyle())
                    .disabled(auth.isSubmitting)
                }

                if !presentation.unsupported {
                    ForEach(interaction.buttons) { button in
                        let label = AuthLocalization.buttonLabel(for: button, in: interaction)
                        let disabled = !button.enabled || button.unsupported != 0 || auth.isSubmitting
                        if button.role == 2 || button.role == 4 {
                            Button(label) { submitInteraction(button: button) }
                                .buttonStyle(PrimaryActionButtonStyle())
                                .disabled(disabled)
                        } else {
                            Button(label) { submitInteraction(button: button) }
                                .buttonStyle(QuietSecondaryButtonStyle())
                                .disabled(disabled)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
        .onAppear { seedFields() }
        .onChange(of: interaction.requestId) { _, _ in
            showOriginalPrompt = false
            seedFields()
        }
    }

    private func seedFields() {
        interactionValues.removeAll()
        for field in interaction.fields where field.type == 3 || field.type == 7 {
            interactionValues[field.id] = account.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func interactionFieldView(_ field: InteractionField) -> some View {
        let label = AuthLocalization.fieldLabel(for: field)
        let binding = Binding<String>(
            get: { interactionValues[field.id] ?? "" },
            set: { raw in
                let filtered = (field.digitsOnly || field.type == 5) ? raw.filter(\.isNumber) : raw
                interactionValues[field.id] = filtered
            }
        )
        let isAccountField = field.type == 3 || field.type == 7
        let showPhonePicker = isAccountField && AuthStore.looksLikePhoneInput(binding.wrappedValue)
        let explicitDial = AuthStore.hasExplicitInternationalPrefix(binding.wrappedValue)

        return VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(AMDLTheme.fontCaptionSemibold)
                .foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))

            if field.type == 2 {
                SecureField(label, text: binding)
                    .textFieldStyle(.plain)
                    .font(AMDLTheme.fontBody)
                    .focused($focusedFieldId, equals: field.id)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .amdlFieldChrome(isFocused: focusedFieldId == field.id, cornerRadius: 11)
            } else {
                TextField(field.type == 5 ? "输入 6 位验证码" : label, text: binding)
                    .textFieldStyle(.plain)
                    .font(field.type == 5 ? AMDLTheme.fontTitle3 : AMDLTheme.fontBody)
                    .monospacedDigit()
                    .focused($focusedFieldId, equals: field.id)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .amdlFieldChrome(isFocused: focusedFieldId == field.id, cornerRadius: 11)
            }

            if showPhonePicker {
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
                    .disabled(explicitDial)
                    if dialSelection == "other" && !explicitDial {
                        TextField("+49", text: $customDialCode)
                            .textFieldStyle(.plain)
                            .font(AMDLTheme.fontMono)
                            .focused($focusedFieldId, equals: "__custom_dial__")
                            .padding(.horizontal, 10)
                            .frame(width: 78, height: 34)
                            .amdlFieldChrome(isFocused: focusedFieldId == "__custom_dial__", cornerRadius: 9)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
        }
    }

    private func submitInteraction(button: InteractionButton) {
        var values: [InteractionFieldValue] = []
        if button.role != 3 {
            for field in interaction.fields {
                var val = interactionValues[field.id] ?? ""
                if field.type == 3 || field.type == 7 {
                    do {
                        val = try AuthStore.normalizeAccountInput(val, dialCode: activeDialCode)
                        if interaction.kind == 4 { account = val }
                    } catch {
                        auth.inlineError = AuthLocalization.errorMessage(
                            for: ServiceAPIError(code: "native_phone_invalid", message: "native_phone_invalid")
                        )
                        return
                    }
                }
                let byteLen = val.utf8.count
                if (field.required && val.isEmpty)
                    || byteLen < field.minBytes
                    || byteLen > field.maxBytes
                    || (field.digitsOnly && !val.allSatisfy(\.isNumber)) {
                    auth.inlineError = "请按要求填写「\(AuthLocalization.fieldLabel(for: field))」。"
                    return
                }
                values.append(InteractionFieldValue(fieldId: field.id, value: val))
            }
        }
        let answer = InteractionAnswer(
            protocolVersion: interaction.protocolVersion,
            scope: interaction.scope,
            attemptId: interaction.attemptId,
            requestId: interaction.requestId,
            disposition: 1,
            buttonId: button.id,
            values: values
        )
        Task { await auth.answerInteraction(answer) }
    }

    private func dismissInteraction(unsupported: Bool) {
        let answer = InteractionAnswer(
            protocolVersion: interaction.protocolVersion,
            scope: interaction.scope,
            attemptId: interaction.attemptId,
            requestId: interaction.requestId,
            disposition: unsupported ? 3 : 2,
            buttonId: nil,
            values: []
        )
        Task { await auth.answerInteraction(answer) }
    }
}
