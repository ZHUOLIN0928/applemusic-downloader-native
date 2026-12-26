import SwiftUI

/// 主操作胶囊按钮（Apple Music 玫红 CTA + 悬停微浮/按压/禁用态）
public struct PrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = reduceMotion ? 1.0 : (configuration.isPressed ? 0.965 : (isHovered ? 1.015 : 1.0))
        configuration.label
            .font(AMDLTheme.fontBodySemibold)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 24)
            .frame(height: 44)
            .background(
                Capsule(style: .continuous)
                    .fill(AMDLTheme.accent(for: colorScheme).opacity(isHovered ? 0.90 : 1.0))
            )
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.36)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 次级安静胶囊按钮（中性哑光填充）
public struct QuietSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let fg = AMDLTheme.primaryText(for: colorScheme)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.965 : 1.0
        configuration.label
            .font(AMDLTheme.fontBodyMedium)
            .foregroundStyle(fg)
            .padding(.horizontal, 20)
            .frame(height: 42)
            .background(
                Capsule(style: .continuous)
                    .fill(isHovered ? fg.opacity(colorScheme == .dark ? 0.22 : 0.14) : AMDLTheme.elevatedSurface(for: colorScheme))
            )
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.38)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 危险/不可逆确认操作次级胶囊按钮
public struct DestructiveSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let danger = AMDLTheme.danger(for: colorScheme)
        let alpha = isHovered ? (colorScheme == .dark ? 0.22 : 0.15) : (colorScheme == .dark ? 0.14 : 0.09)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        configuration.label
            .font(AMDLTheme.fontBodyMedium)
            .foregroundStyle(danger)
            .padding(.horizontal, 18)
            .frame(height: 38)
            .background(Capsule(style: .continuous).fill(danger.opacity(alpha)))
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.38)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 工具栏内部图标按钮（38×38 圆形悬停背板）
public struct ToolbarIconButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isActive: Bool
    @ViewState private var isHovered: Bool = false
    public init(isActive: Bool = false) { self.isActive = isActive }

    public func makeBody(configuration: Configuration) -> some View {
        let bg: Color = isActive
            ? AMDLTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.18 : 0.12)
            : (isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.08) : .clear)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.92 : 1.0
        configuration.label
            .foregroundStyle(isActive ? AMDLTheme.accent(for: colorScheme) : .primary)
            .frame(width: 38, height: 38)
            .background(Circle().fill(bg))
            .contentShape(Circle())
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.35)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 轻量幽灵图标按钮
public struct GhostIconButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat
    let filledBackground: Bool
    @ViewState private var isHovered: Bool = false
    public init(size: CGFloat = 32, filledBackground: Bool = false) {
        self.size = size
        self.filledBackground = filledBackground
    }

    public func makeBody(configuration: Configuration) -> some View {
        let fg = AMDLTheme.primaryText(for: colorScheme)
        let bgOpacity = isHovered ? (colorScheme == .dark ? 0.20 : 0.12) : (filledBackground ? (colorScheme == .dark ? 0.11 : 0.07) : 0.0)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.92 : 1.0
        configuration.label
            .frame(width: size, height: size)
            .background(Circle().fill(fg.opacity(bgOpacity)))
            .contentShape(Circle())
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.35)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 行内文字操作按钮
public struct InlineTextButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let prominent: Bool
    @ViewState private var isHovered: Bool = false
    public init(prominent: Bool = false) { self.prominent = prominent }

    public func makeBody(configuration: Configuration) -> some View {
        let fg = prominent ? AMDLTheme.accent(for: colorScheme) : (isHovered ? AMDLTheme.primaryText(for: colorScheme) : AMDLTheme.secondaryText(for: colorScheme))
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        configuration.label
            .font(AMDLTheme.fontFootnoteMedium)
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(isHovered ? AMDLTheme.primaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.10 : 0.06) : .clear))
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.35)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 专辑/卡片交互样式
public struct SubtleCardButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cornerRadius: CGFloat
    let isSelected: Bool
    let fillWhenIdle: Bool
    @ViewState private var isHovered: Bool = false
    public init(cornerRadius: CGFloat = 12, isSelected: Bool = false, fillWhenIdle: Bool = false) {
        self.cornerRadius = cornerRadius
        self.isSelected = isSelected
        self.fillWhenIdle = fillWhenIdle
    }

    public func makeBody(configuration: Configuration) -> some View {
        let fill: Color = isSelected ? AMDLTheme.elevatedSurface(for: colorScheme)
            : (isHovered ? AMDLTheme.elevatedSurface(for: colorScheme).opacity(0.85) : (fillWhenIdle ? AMDLTheme.surface(for: colorScheme) : .clear))
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.985 : 1.0
        configuration.label
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.42)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 曲目列表行交互样式
public struct TrackRowButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isSelected: Bool
    @ViewState private var isHovered: Bool = false
    public init(isSelected: Bool = false) { self.isSelected = isSelected }

    public func makeBody(configuration: Configuration) -> some View {
        let bg: Color = isSelected
            ? AMDLTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.10)
            : (isHovered ? AMDLTheme.primaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.08 : 0.05) : .clear)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.992 : 1.0
        configuration.label
            .background(RoundedRectangle(cornerRadius: AMDLTheme.radiusControl, style: .continuous).fill(bg))
            .contentShape(RoundedRectangle(cornerRadius: AMDLTheme.radiusControl, style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.42)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 分段/胶囊切换项按钮（配合 matchedGeometryEffect）
public struct QuietSegmentButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isSelected: Bool
    @ViewState private var isHovered: Bool = false
    public init(isSelected: Bool) { self.isSelected = isSelected }

    public func makeBody(configuration: Configuration) -> some View {
        let fg = AMDLTheme.primaryText(for: colorScheme)
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        configuration.label
            .foregroundStyle(isSelected ? fg : fg.opacity(isHovered ? 0.92 : 0.72))
            .background(Capsule(style: .continuous).fill(!isSelected && isHovered ? fg.opacity(colorScheme == .dark ? 0.09 : 0.06) : .clear))
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.4)
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// 通透液态玻璃悬浮控制按钮（WWDC25/26 Liquid Glass）
public struct FloatingGlassControlButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isCircle: Bool
    let size: CGFloat
    let clear: Bool
    public init(isCircle: Bool = false, size: CGFloat = 38, clear: Bool = false) {
        self.isCircle = isCircle
        self.size = size
        self.clear = clear
    }

    public func makeBody(configuration: Configuration) -> some View {
        let baseGlass: Glass = clear ? .clear : .regular
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.94 : 1.0
        Group {
            if isCircle {
                configuration.label
                    .foregroundStyle(.primary)
                    .frame(width: size, height: size)
                    .contentShape(Circle())
                    .glassEffect(baseGlass.interactive(), in: .circle)
            } else {
                configuration.label
                    .foregroundStyle(.primary)
                    .frame(minHeight: size)
                    .contentShape(Capsule(style: .continuous))
                    .glassEffect(baseGlass.interactive(), in: .capsule)
            }
        }
        .scaleEffect(scale)
        .opacity(isEnabled ? 1.0 : 0.36)
        .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
