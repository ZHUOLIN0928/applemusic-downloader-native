import SwiftUI
import AppKit

// MARK: - Progressive Top Edge Blur Backdrop

/// 配合 ScrollView 原生 `.scrollEdgeEffectStyle(.soft, for: .top)` 提供柔和顶缘渐变，
/// 不再叠加 `.ultraThinMaterial.mask` 防止 SwiftUI 转场时 AppKit NSVisualEffectView 丢失遮罩闪出黑色矩形。
public struct ProgressiveTopEdgeBlur: View {
    @Environment(\.colorScheme) private var colorScheme
    let height: CGFloat

    public init(height: CGFloat = 92) {
        self.height = height
    }

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: AMDLTheme.canvas(for: colorScheme).opacity(0.94), location: 0.0),
                .init(color: AMDLTheme.canvas(for: colorScheme).opacity(0.76), location: 0.45),
                .init(color: AMDLTheme.canvas(for: colorScheme).opacity(0.32), location: 0.78),
                .init(color: AMDLTheme.canvas(for: colorScheme).opacity(0.0), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

// MARK: - Native macOS 26/27 Liquid Glass & Concentric Surface Modifiers

private struct NativeLiquidGlassCapsuleModifier: ViewModifier {
    let interactive: Bool
    let clear: Bool

    func body(content: Content) -> some View {
        let baseGlass: Glass = clear ? .clear : .regular
        content.glassEffect(interactive ? baseGlass.interactive() : baseGlass, in: .capsule)
    }
}

private struct NativeLiquidGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    let clear: Bool

    func body(content: Content) -> some View {
        let baseGlass: Glass = clear ? .clear : .regular
        content.glassEffect(
            interactive ? baseGlass.interactive() : baseGlass,
            in: .rect(cornerRadius: cornerRadius)
        )
    }
}

private struct QuietSurfaceCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AMDLTheme.surface(for: colorScheme))
            )
    }
}

private struct AMDLFieldChromeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let isFocused: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AMDLTheme.canvas(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFocused
                            ? AMDLTheme.accent(for: colorScheme).opacity(0.82)
                            : Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.14),
                        lineWidth: isFocused ? 1.5 : 1.0
                    )
            )
            .animation(AMDLTheme.springHover, value: isFocused)
    }
}

public extension View {
    /// 悬浮液态玻璃胶囊（默认 `.regular` 动态适应底层明暗确保文字高对比度可读）
    func nativeLiquidGlassCapsule(interactive: Bool = true, clear: Bool = false) -> some View {
        modifier(NativeLiquidGlassCapsuleModifier(interactive: interactive, clear: clear))
    }

    /// 悬浮液态玻璃圆角面板（用于迷你播放器、队列浮层与检视器）
    func nativeLiquidGlassPanel(
        cornerRadius: CGFloat = AMDLTheme.radiusPanel,
        interactive: Bool = false,
        clear: Bool = false
    ) -> some View {
        modifier(NativeLiquidGlassPanelModifier(cornerRadius: cornerRadius, interactive: interactive, clear: clear))
    }

    func nativeSoftTopEdgeBlur() -> some View {
        self.scrollEdgeEffectStyle(.soft, for: .top)
    }

    func nativeSoftVerticalEdgeBlur() -> some View {
        self.scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    func nativeSoftHorizontalEdgeBlur() -> some View {
        self.scrollEdgeEffectStyle(.soft, for: .horizontal)
    }

    /// 深色模式下无亮边光环的安静哑光卡片
    func quietSurfaceCard(cornerRadius: CGFloat = AMDLTheme.radiusCard) -> some View {
        modifier(QuietSurfaceCardModifier(cornerRadius: cornerRadius))
    }

    /// 聚焦描边修饰器，用于自定义文本输入框
    func amdlFieldChrome(isFocused: Bool, cornerRadius: CGFloat = AMDLTheme.radiusControl) -> some View {
        modifier(AMDLFieldChromeModifier(isFocused: isFocused, cornerRadius: cornerRadius))
    }

    /// 原生悬浮细滚动条（`.overlay` 风格）：滚动即浮现可拖拽，绝不挤占右侧常驻灰槽
    func forceOverlayScrollbars(topInset: CGFloat = 0) -> some View {
        self
            .scrollIndicators(.automatic)
            .background(OverlayScrollerStyleEnforcer(topInset: topInset).allowsHitTesting(false))
    }

    /// Apple 原生数字变更模糊+上下滚动过渡
    func numericRollTransition() -> some View {
        self.contentTransition(.numericText())
    }
}

// MARK: - Thin Transparent Overlay Scroller

/// 强制 macOS 原生悬浮细滚动条（`.overlay`）：
/// - 即使接入外置鼠标或系统设为“始终显示滚动条”，也绝不挤占右侧 15pt 灰槽；
/// - 覆盖 `layout()`、`viewDidMoveToSuperview()`、`viewDidMoveToWindow()` 确保动态挂载的所有 `NSScrollView` 生效。
public struct OverlayScrollerStyleEnforcer: NSViewRepresentable {
    let topInset: CGFloat

    public init(topInset: CGFloat = 0) {
        self.topInset = topInset
    }

    public func makeNSView(context: Context) -> EnforcerView {
        let v = EnforcerView()
        v.topInset = topInset
        return v
    }

    public func updateNSView(_ nsView: EnforcerView, context: Context) {
        if abs(nsView.topInset - topInset) > 0.5 {
            nsView.topInset = topInset
        }
        nsView.applyOverlayStyle()
    }

    public static func dismantleNSView(_ nsView: EnforcerView, coordinator: ()) {
        nsView.teardown()
    }

    public final class EnforcerView: NSView {
        var topInset: CGFloat = 0
        nonisolated(unsafe) private var styleObserver: NSObjectProtocol?

        public override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            applyOverlayStyle()
        }

        public override func layout() {
            super.layout()
            applyOverlayStyle()
        }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            teardown()
            guard window != nil else { return }
            applyOverlayStyle()
            styleObserver = NotificationCenter.default.addObserver(
                forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyOverlayStyle() }
            }
        }

        func teardown() {
            if let obs = styleObserver {
                NotificationCenter.default.removeObserver(obs)
                styleObserver = nil
            }
        }

        deinit {
            if let obs = styleObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func applyOverlayStyle() {
            for sv in collectTargetScrollViews() {
                if sv.scrollerStyle != .overlay {
                    sv.scrollerStyle = .overlay
                }
                if !sv.autohidesScrollers {
                    sv.autohidesScrollers = true
                }
                if sv.drawsBackground {
                    sv.drawsBackground = false
                }
                if !(sv.verticalScroller is ThinTransparentOverlayScroller) {
                    let thin = ThinTransparentOverlayScroller()
                    thin.scrollerStyle = .overlay
                    thin.controlSize = .small
                    sv.verticalScroller = thin
                }
                if topInset > 0 {
                    let target = NSEdgeInsets(top: topInset, left: 0, bottom: 8, right: 0)
                    if abs(sv.scrollerInsets.top - target.top) > 0.5 {
                        sv.scrollerInsets = target
                    }
                }
            }
        }

        private func collectTargetScrollViews() -> [NSScrollView] {
            var results: [NSScrollView] = []
            var seen = Set<ObjectIdentifier>()

            func appendIfNew(_ sv: NSScrollView) {
                let id = ObjectIdentifier(sv)
                if seen.insert(id).inserted {
                    results.append(sv)
                }
            }

            func traverse(_ view: NSView, depth: Int) {
                if let sv = view as? NSScrollView {
                    appendIfNew(sv)
                }
                guard depth > 0 else { return }
                for sub in view.subviews {
                    traverse(sub, depth: depth - 1)
                }
            }

            if let enclosing = enclosingScrollView {
                appendIfNew(enclosing)
            }

            var current: NSView? = superview
            for _ in 0..<8 {
                guard let container = current else { break }
                if let sv = container as? NSScrollView {
                    appendIfNew(sv)
                }
                for sibling in container.subviews {
                    traverse(sibling, depth: 5)
                }
                current = container.superview
            }
            return results
        }
    }
}

/// 极细、完全透明轨道的原生悬浮滚动条（零实体灰槽背景，细巧半透明胶囊滑块）
public final class ThinTransparentOverlayScroller: NSScroller {
    public override class var isCompatibleWithOverlayScrollers: Bool { true }

    public override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        10
    }

    public override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // 完全透明轨道，绝不绘制不透明灰槽
    }

    public override func drawKnob() {
        let knobRect = rect(for: .knob)
        guard knobRect.height > 4 else { return }
        let width: CGFloat = 5.0
        let x = knobRect.maxX - width - 2.5
        let insetRect = NSRect(x: x, y: knobRect.minY + 2, width: width, height: max(18, knobRect.height - 4))
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color = isDark ? NSColor.white.withAlphaComponent(0.36) : NSColor.black.withAlphaComponent(0.28)
        color.setFill()
        NSBezierPath(roundedRect: insetRect, xRadius: width * 0.5, yRadius: width * 0.5).fill()
    }
}
