import AMDLCore
import AppKit
import ImageIO
import SwiftUI

/// 统一语义空状态组件
public struct AMDLEmptyStateView: View {
    @Environment(\.colorScheme) private var colorScheme
    let symbol: String, title: String, actionTitle: String?, action: (() -> Void)?

    public init(symbol: String, title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.symbol = symbol; self.title = title; self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(AMDLTheme.iconEmpty).foregroundStyle(AMDLTheme.secondaryText(for: colorScheme))
            Text(title).font(AMDLTheme.fontTitle3).foregroundStyle(AMDLTheme.primaryText(for: colorScheme))
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(PrimaryActionButtonStyle()).padding(.top, 4)
            }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 弹窗内联反馈条（绝不依赖会被 Sheet 遮挡的父窗口 Toast）
public struct InlineFeedbackBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: String, isError: Bool, onDismiss: (() -> Void)?

    public init(message: String, isError: Bool = false, onDismiss: (() -> Void)? = nil) {
        self.message = message; self.isError = isError; self.onDismiss = onDismiss
    }

    public var body: some View {
        let danger = AMDLTheme.danger(for: colorScheme), fg = isError ? danger : AMDLTheme.primaryText(for: colorScheme)
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill").font(AMDLTheme.iconRegular).foregroundStyle(fg)
            Text(message).font(AMDLTheme.fontFootnoteMedium).foregroundStyle(fg).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let onDismiss {
                Button(action: onDismiss) { Image(systemName: "xmark").font(AMDLTheme.iconMicro).foregroundStyle(AMDLTheme.secondaryText(for: colorScheme)) }
                    .buttonStyle(GhostIconButtonStyle(size: 24)).help("关闭提示")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: AMDLTheme.radiusControl, style: .continuous).fill(isError ? danger.opacity(colorScheme == .dark ? 0.16 : 0.10) : AMDLTheme.elevatedSurface(for: colorScheme)))
    }
}

/// 悬浮液态玻璃胶囊 Toast HUD
public struct FloatingToastHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: String, isError: Bool, triggerId: Int
    public init(message: String, isError: Bool = false, triggerId: Int = 0) { self.message = message; self.isError = isError; self.triggerId = triggerId }
    public var body: some View {
        HStack(spacing: 10) {
            if isError { Image(systemName: "exclamationmark.circle.fill").font(AMDLTheme.iconLarge).foregroundStyle(AMDLTheme.danger(for: colorScheme)) }
            else { AnimatedSuccessCheckmarkView(triggerId: triggerId) }
            Text(message).font(AMDLTheme.fontFootnoteMedium).foregroundStyle(AMDLTheme.primaryText(for: colorScheme)).lineLimit(2)
        }.padding(.horizontal, 18).padding(.vertical, 11).nativeLiquidGlassCapsule(interactive: false, clear: false)
    }
}

/// 弹性绿圆弹出 + 光环外扩消散 + 矢量对勾路径绘制
public struct AnimatedSuccessCheckmarkView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let triggerId: Int
    @ViewState private var circleScale: CGFloat = 0.35
    @ViewState private var circleOpacity: Double = 0
    @ViewState private var checkProgress: CGFloat = 0
    @ViewState private var haloScale: CGFloat = 0.72
    @ViewState private var haloOpacity: Double = 0
    public init(triggerId: Int) { self.triggerId = triggerId }
    public var body: some View {
        ZStack {
            Circle().stroke(Color(hex: 0x30D158), lineWidth: 2).scaleEffect(haloScale).opacity(haloOpacity)
            Circle().fill(Color(hex: 0x30D158)).scaleEffect(circleScale).opacity(circleOpacity)
            CheckmarkStrokeShape().trim(from: 0, to: checkProgress).stroke(Color.white, style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)).padding(5).scaleEffect(circleScale)
        }.frame(width: 22, height: 22)
        .task(id: triggerId) {
            if reduceMotion { circleScale = 1; circleOpacity = 1; checkProgress = 1; haloOpacity = 0; return }
            circleScale = 0.35; circleOpacity = 0; checkProgress = 0; haloScale = 0.72; haloOpacity = 0.55
            withAnimation(.spring(duration: 0.44, bounce: 0.46)) { circleScale = 1; circleOpacity = 1 }
            withAnimation(.easeOut(duration: 0.58)) { haloScale = 1.55; haloOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(110)); guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.36, bounce: 0.20)) { checkProgress = 1 }
        }
    }
}

private struct CheckmarkStrokeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.minX + r.width * 0.14, y: r.minY + r.height * 0.52))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.78))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.88, y: r.minY + r.height * 0.24)); return p
    }
}

/// Liquid Glass 分段选择器（GlassEffectContainer + matchedGeometryEffect）
public struct LiquidGlassSegmentedControl<Option: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let options: [Option], selected: Option, label: (Option) -> String
    var height: CGFloat = 34, horizontalPadding: CGFloat = 14, fullWidth: Bool = false
    let onSelect: (Option) -> Void
    @Namespace private var thumbNamespace

    public init(options: [Option], selected: Option, height: CGFloat = 34, horizontalPadding: CGFloat = 14, fullWidth: Bool = false, label: @escaping (Option) -> String, onSelect: @escaping (Option) -> Void) {
        self.options = options; self.selected = selected; self.height = height
        self.horizontalPadding = horizontalPadding; self.fullWidth = fullWidth; self.label = label; self.onSelect = onSelect
    }

    public var body: some View {
        GlassEffectContainer(spacing: 2) {
            HStack(spacing: 2) {
                ForEach(options, id: \.self) { option in
                    let isSelected = (option == selected)
                    Button {
                        guard !isSelected else { return }
                        withAnimation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion)) { onSelect(option) }
                    } label: {
                        Text(label(option)).font(isSelected ? AMDLTheme.fontFootnoteMedium.weight(.semibold) : AMDLTheme.fontFootnoteMedium)
                            .lineLimit(1).padding(.horizontal, fullWidth ? 6 : horizontalPadding)
                            .frame(maxWidth: fullWidth ? .infinity : nil).frame(height: height)
                            .background {
                                if isSelected {
                                    Capsule(style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.92))
                                        .matchedGeometryEffect(id: "liquidGlassSegmentThumb", in: thumbNamespace)
                                }
                            }
                    }.buttonStyle(QuietSegmentButtonStyle(isSelected: isSelected))
                }
            }.padding(3).nativeLiquidGlassCapsule(interactive: true, clear: false)
        }
    }
}

/// Liquid Glass 下拉菜单选择器选项与控件
public struct LiquidGlassMenuOption<Value: Hashable>: Identifiable {
    public let id: Value, title: String, value: Value
    public init(title: String, value: Value) { self.id = value; self.title = title; self.value = value }
}

public struct LiquidGlassMenuPicker<Value: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: Value
    let options: [LiquidGlassMenuOption<Value>]
    var isDisabled: Bool = false

    public init(selection: Binding<Value>, options: [LiquidGlassMenuOption<Value>], isDisabled: Bool = false) {
        self._selection = selection; self.options = options; self.isDisabled = isDisabled
    }

    public var body: some View {
        let currentTitle = options.first(where: { $0.value == selection })?.title ?? ""
        Menu {
            ForEach(options) { opt in
                Button { selection = opt.value } label: { HStack { Text(opt.title); if opt.value == selection { Spacer(); Image(systemName: "checkmark") } } }
            }
        } label: {
            HStack(spacing: 6) {
                Text(currentTitle).font(AMDLTheme.fontFootnoteMedium).foregroundStyle(AMDLTheme.primaryText(for: colorScheme)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(AMDLTheme.iconMicro).foregroundStyle(.secondary)
            }.padding(.horizontal, 14).frame(height: 38).nativeLiquidGlassCapsule(interactive: !isDisabled, clear: false)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(isDisabled).opacity(isDisabled ? 0.45 : 1.0)
    }
}

/// 液态光泽进度条（平滑弹簧宽度 + 活跃态 60Hz 高光扫过）
public struct AnimatedLiquidProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    let progress: Double, isActive: Bool, height: CGFloat

    public init(progress: Double, isActive: Bool, height: CGFloat = 6) {
        self.progress = progress; self.isActive = isActive; self.height = height
    }

    public var body: some View {
        let clamped = min(max(progress, 0), 1)
        GeometryReader { geo in
            let fillW = geo.size.width * clamped
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(AMDLTheme.hairline(for: colorScheme))
                Capsule(style: .continuous).fill(AMDLTheme.accent(for: colorScheme)).frame(width: max(0, fillW))
                    .overlay {
                        if isActive && !reduceMotion && controlActiveState != .inactive && fillW > 6 {
                            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { ctx in
                                let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                                let band = max(44, fillW * 0.42), travel = fillW + band
                                LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing).frame(width: band).offset(x: -travel * 0.5 + travel * phase)
                            }
                        }
                    }.clipShape(Capsule(style: .continuous)).animation(AMDLTheme.motion(AMDLTheme.springSelect, reduceMotion: reduceMotion), value: clamped)
            }
        }.frame(height: height)
    }
}

/// Apple Music 动态均衡器波形柱
public struct PlayingEqualizerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    let isPlaying: Bool, barCount: Int, color: Color?

    public init(isPlaying: Bool, barCount: Int = 3, color: Color? = nil) {
        self.isPlaying = isPlaying; self.barCount = max(1, barCount); self.color = color
    }

    public var body: some View {
        let tint = color ?? AMDLTheme.accent(for: colorScheme)
        let shouldAnimate = isPlaying && !reduceMotion && controlActiveState != .inactive
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !shouldAnimate)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { i in
                    let wave = 0.5 + 0.5 * sin(t * (5.2 + Double(i) * 0.85) + Double(i) * 1.3)
                    let fraction: CGFloat = shouldAnimate ? (0.28 + 0.72 * CGFloat(wave)) : 0.22
                    Capsule(style: .continuous).fill(tint).frame(width: 2.5).scaleEffect(x: 1, y: fraction, anchor: .bottom)
                }
            }
        }.frame(height: 14).animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: isPlaying)
    }
}

/// 1:1 直接操纵交互式时间轴滑块（悬停/拖拽平滑加粗并显现圆点）
public struct InteractiveScrubSlider: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var value: Double
    let range: ClosedRange<Double>, onEditingChanged: (Bool) -> Void
    @ViewState private var isHovered: Bool = false
    @ViewState private var isDragging: Bool = false
    public init(value: Binding<Double>, range: ClosedRange<Double>, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        self._value = value; self.range = range; self.onEditingChanged = onEditingChanged
    }
    public var body: some View {
        let span = max(range.upperBound - range.lowerBound, .ulpOfOne), fraction = min(max((value - range.lowerBound) / span, 0), 1)
        let engaged = isHovered || isDragging, trackH: CGFloat = engaged ? 8 : 4
        GeometryReader { geo in
            let w = max(geo.size.width, 1), fillW = w * fraction
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(AMDLTheme.primaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.14)).frame(height: trackH)
                Capsule(style: .continuous).fill(engaged ? AMDLTheme.accent(for: colorScheme) : AMDLTheme.primaryText(for: colorScheme).opacity(0.86)).frame(width: fillW, height: trackH)
                Circle().fill(Color.white).frame(width: 14, height: 14).overlay(Circle().strokeBorder(AMDLTheme.hairline(for: colorScheme), lineWidth: 0.5))
                    .offset(x: min(max(fillW - 7, 0), max(w - 14, 0))).scaleEffect(engaged ? 1.0 : 0.01).opacity(engaged ? 1.0 : 0.0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in if !isDragging { isDragging = true; onEditingChanged(true) }; value = range.lowerBound + Double(min(max(drag.location.x / w, 0), 1)) * span }
                .onEnded { _ in isDragging = false; onEditingChanged(false) })
            .onHover { isHovered = $0 }
            .animation(AMDLTheme.motion(AMDLTheme.springInteractive, reduceMotion: reduceMotion), value: engaged)
        }.frame(height: 18)
    }
}

/// 解码后封面位图内存缓存（64MB 上限，随磁盘缓存清理同步清空）
private final class DecodedArtworkCache: @unchecked Sendable {
    static let shared = DecodedArtworkCache()
    private let cache = NSCache<NSString, NSImage>()
    private var clearObserver: NSObjectProtocol?

    private init() {
        cache.totalCostLimit = 64 * 1024 * 1024
        clearObserver = NotificationCenter.default.addObserver(
            forName: ArtworkCache.didClearNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cache.removeAllObjects()
        }
    }

    deinit {
        if let clearObserver {
            NotificationCenter.default.removeObserver(clearObserver)
        }
    }

    func image(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func insert(_ image: NSImage, for key: String, byteCost: Int) {
        cache.setObject(image, forKey: key as NSString, cost: max(1, byteCost))
    }
}

private func downsampleArtwork(data: Data, maxPixelSize: Int) -> (NSImage, Int)? {
    let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else { return nil }
    let thumbOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { return nil }
    let cost = cgImage.width * cgImage.height * 4
    let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    return (image, cost)
}

/// 异步专辑封面加载器（复用 ArtworkCache.shared 磁盘缓存与并发去重，后台 ImageIO 下采样解码）
public struct RemoteArtworkView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: URL?, cornerRadius: CGFloat, badgeText: String?, placeholderSymbol: String, enableHoverZoom: Bool, maxPixelSize: Int
    @ViewState private var loadedImage: NSImage?
    @ViewState private var isHovered: Bool = false

    public init(url: URL?, cornerRadius: CGFloat = AMDLTheme.radiusArtwork, badgeText: String? = nil, placeholderSymbol: String = "music.note", enableHoverZoom: Bool = false, maxPixelSize: Int = 600) {
        self.url = url; self.cornerRadius = cornerRadius; self.badgeText = badgeText; self.placeholderSymbol = placeholderSymbol; self.enableHoverZoom = enableHoverZoom; self.maxPixelSize = maxPixelSize
    }

    private var cacheKey: String? {
        url.map { "\($0.absoluteString)|\(maxPixelSize)" }
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let currentImage = loadedImage ?? cacheKey.flatMap { DecodedArtworkCache.shared.image(for: $0) }
        ZStack(alignment: .bottomTrailing) {
            AMDLTheme.surface(for: colorScheme)
                .overlay {
                    if let image = currentImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(enableHoverZoom && isHovered && !reduceMotion ? 1.025 : 1.0)
                            .animation(AMDLTheme.motion(AMDLTheme.springHover, reduceMotion: reduceMotion), value: isHovered)
                            .transition(.opacity)
                    } else {
                        Image(systemName: placeholderSymbol)
                            .font(AMDLTheme.iconLarge)
                            .foregroundStyle(AMDLTheme.tertiaryText(for: colorScheme))
                    }
                }
                .clipped()
                .clipShape(shape)
                .overlay(shape.strokeBorder(AMDLTheme.hairline(for: colorScheme), lineWidth: 1))
            if let badgeText, !badgeText.isEmpty {
                Text(badgeText).font(AMDLTheme.fontMicro).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.black.opacity(0.62))).padding(6)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .onHover { if enableHoverZoom { isHovered = $0 } }
        .task(id: cacheKey) {
            guard let url, let key = cacheKey else { loadedImage = nil; return }
            if let cached = DecodedArtworkCache.shared.image(for: key) { loadedImage = cached; return }
            loadedImage = nil
            let data: Data?
            if url.isFileURL {
                data = try? await Task.detached(priority: .userInitiated) { try Data(contentsOf: url) }.value
            } else {
                data = await ArtworkCache.shared.data(for: url)
            }
            guard !Task.isCancelled, let data else { return }
            let targetPixels = maxPixelSize
            let decoded = await Task.detached(priority: .userInitiated) {
                downsampleArtwork(data: data, maxPixelSize: targetPixels)
            }.value
            guard !Task.isCancelled, let (image, cost) = decoded else { return }
            DecodedArtworkCache.shared.insert(image, for: key, byteCost: cost)
            withAnimation(AMDLTheme.motion(AMDLTheme.springQuickFade, reduceMotion: reduceMotion)) { loadedImage = image }
        }
    }
}
