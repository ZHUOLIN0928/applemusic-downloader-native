import SwiftUI

/// 直接绑定 SwiftUI 原生 `@propertyWrapper struct State<Value>`，
/// 兼容纯 CommandLineTools（macOS 27.3 SDK）无需 Xcode 专属 SwiftUIMacros 插件。
public typealias ViewState<Value> = SwiftUI.State<Value>

/// Apple Music 原生客户端设计令牌：柔和深炭灰 / 纯白极简 + macOS 26/27 原生 Liquid Glass
public enum AMDLTheme {
    // MARK: - Monochrome Surface & Text Tokens

    public static func canvas(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x18181A) : Color(hex: 0xFFFFFF)
    }

    public static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x232326) : Color(hex: 0xF5F5F7)
    }

    public static func elevatedSurface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2F2F33) : Color(hex: 0xEAEAEF)
    }

    public static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x1D1D1F)
    }

    public static func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x9E9EA4) : Color(hex: 0x6E6E73)
    }

    public static func tertiaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x6E6E76) : Color(hex: 0x8E8E93)
    }

    public static func hairline(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    // MARK: - Brand Accent & Semantic Colors (accent 仅用于播放/选中态、进度条与主 CTA)

    public static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFA2D48) : Color(hex: 0xD60017)
    }

    public static func success(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x30D158) : Color(hex: 0x248A3D)
    }

    public static func warning(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFD60A) : Color(hex: 0xB25000)
    }

    public static func danger(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF453A) : Color(hex: 0xD70015)
    }

    // MARK: - Semantic Typography Ramp (Apple Music macOS Desktop Scale)

    public static let fontMicro = Font.system(size: 11.5, weight: .medium)
    public static let fontMono = Font.system(size: 12.5, weight: .regular, design: .monospaced)
    public static let fontCaption = Font.system(size: 13, weight: .regular)
    public static let fontCaptionSemibold = Font.system(size: 13, weight: .semibold)
    public static let fontFootnote = Font.system(size: 13.5, weight: .regular)
    public static let fontFootnoteMedium = Font.system(size: 13.5, weight: .medium)
    public static let fontSubheadline = Font.system(size: 14, weight: .regular)
    public static let fontSubheadlineMedium = Font.system(size: 14, weight: .medium)
    public static let fontSubheadlineSemibold = Font.system(size: 14, weight: .semibold)
    public static let fontBody = Font.system(size: 15, weight: .regular)
    public static let fontBodyMedium = Font.system(size: 15, weight: .medium)
    public static let fontBodySemibold = Font.system(size: 15, weight: .semibold)
    public static let fontSidebarItem = Font.system(size: 15, weight: .medium)
    public static let fontSidebarCount = Font.system(size: 12.5, weight: .medium)
    public static let fontSidebarHeader = Font.system(size: 13, weight: .semibold)
    public static let fontHeadline = Font.system(size: 17, weight: .semibold)
    public static let fontTitle3 = Font.system(size: 21, weight: .semibold)
    public static let fontTitle2 = Font.system(size: 25, weight: .bold)
    public static let fontTitle1 = Font.system(size: 32, weight: .bold)
    public static let fontDisplay = Font.system(size: 38, weight: .bold)
    public static let fontLyricActive = Font.system(size: 36, weight: .bold)
    public static let fontLyricInactive = Font.system(size: 26, weight: .semibold)

    // MARK: - Semantic Icon Scales

    public static let iconMicro = Font.system(size: 11.5, weight: .semibold)
    public static let iconSmall = Font.system(size: 13.5, weight: .semibold)
    public static let iconRegular = Font.system(size: 16, weight: .medium)
    public static let iconMedium = Font.system(size: 18.5, weight: .medium)
    public static let iconLarge = Font.system(size: 22, weight: .medium)
    public static let iconActionLarge = Font.system(size: 28, weight: .medium)
    public static let iconEmpty = Font.system(size: 42, weight: .ultraLight)
    public static let iconHero = Font.system(size: 52, weight: .ultraLight)

    // MARK: - Concentric Corner Radii

    public static let radiusCard: CGFloat = 14
    public static let radiusArtwork: CGFloat = 10
    public static let radiusArtworkSmall: CGFloat = 6
    public static let radiusControl: CGFloat = 10
    public static let radiusPanel: CGFloat = 22
    public static let radiusCapsule: CGFloat = 999

    // MARK: - Interruptible Spring Curves (WWDC23 Springs + Reduce Motion Support)

    public static let springSelect = Animation.spring(duration: 0.30, bounce: 0.08)
    public static let springEmerge = Animation.spring(duration: 0.34, bounce: 0.0)
    public static let springRecede = Animation.spring(duration: 0.22, bounce: 0.0)
    public static let springPage = Animation.spring(duration: 0.36, bounce: 0.0)
    public static let springHover = Animation.spring(duration: 0.18, bounce: 0.0)
    public static let springQuickFade = Animation.easeOut(duration: 0.16)
    public static let springPlayArt = Animation.spring(duration: 0.55, bounce: 0.22)
    public static let springInteractive = Animation.spring(duration: 0.24, bounce: 0.14)

    public static func motion(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.14) : animation
    }

    public static func regionDisplayName(for code: String) -> String {
        switch code.lowercased() {
        case "us": "美国 (US)"
        case "cn": "中国大陆 (CN)"
        case "hk": "香港 (HK)"
        case "tw": "台湾 (TW)"
        case "jp": "日本 (JP)"
        case "kr": "韩国 (KR)"
        case "gb": "英国 (GB)"
        default: code.uppercased()
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
