import SwiftUI
import AppKit

// MARK: - Seamless Window Titlebar, Auto Leading Safe Inset, Drag Protection & Toolbar Visibility

/// 无缝透明标题栏：彻底消除顶栏割裂线，完好保留原生 Toolbar 与侧栏折叠按钮。
public struct SeamlessTitlebarConfigurator: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> TitlebarHostView { TitlebarHostView() }
    public func updateNSView(_ nsView: TitlebarHostView, context: Context) {}

    public final class TitlebarHostView: NSView {
        private weak var configuredWindow: NSWindow?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window !== configuredWindow else { return }
            configuredWindow = window
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarSeparatorStyle = .none
        }
    }
}

/// 动态测量红绿灯与原生侧栏折叠按钮的真实右边界，防止侧栏折叠时悬浮控件与交通灯重叠。
public struct WindowLeadingControlsSafeInsetReader: NSViewRepresentable {
    let isSidebarHidden: Bool
    let onMeasure: (CGFloat) -> Void

    public init(isSidebarHidden: Bool, onMeasure: @escaping (CGFloat) -> Void) {
        self.isSidebarHidden = isSidebarHidden
        self.onMeasure = onMeasure
    }

    public func makeNSView(context: Context) -> InsetProbeView {
        let v = InsetProbeView()
        v.onMeasure = onMeasure
        return v
    }

    public func updateNSView(_ nsView: InsetProbeView, context: Context) {
        nsView.onMeasure = onMeasure
        nsView.isSidebarHidden = isSidebarHidden
        nsView.remeasure()
    }

    public final class InsetProbeView: NSView {
        var isSidebarHidden: Bool = false
        var onMeasure: ((CGFloat) -> Void)?
        private var lastReported: CGFloat = -1

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            remeasure()
        }

        public override func layout() {
            super.layout()
            remeasure()
        }

        func remeasure() {
            guard isSidebarHidden else {
                report(0)
                return
            }
            guard let window else {
                report(144)
                return
            }
            var maxRight: CGFloat = 78
            if let zoomBtn = window.standardWindowButton(.zoomButton) {
                let rectInWin = zoomBtn.convert(zoomBtn.bounds, to: nil)
                maxRight = max(maxRight, rectInWin.maxX)
            }
            let computed = ceil(maxRight + 62)
            report(max(136, computed))
        }

        private func report(_ val: CGFloat) {
            guard abs(val - lastReported) > 1 else { return }
            lastReported = val
            let cb = onMeasure
            Task { @MainActor in cb?(val) }
        }
    }
}

/// 顶栏安全拖拽区：不开启全局 `isMovableByWindowBackground`，避免劫持文本选择与列表交互。
public struct TopBarWindowDragGuard: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> DragGuardNSView { DragGuardNSView() }
    public func updateNSView(_ nsView: DragGuardNSView, context: Context) {}

    public final class DragGuardNSView: NSView {
        public override var mouseDownCanMoveWindow: Bool { true }

        public override func mouseDown(with event: NSEvent) {}

        public override func mouseDragged(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// 沉浸/全屏时隐藏与恢复原生窗口工具栏，并同步 macOS 全屏生命周期回主状态机。
public struct WindowToolbarVisibilityController: NSViewRepresentable {
    let isHidden: Bool
    let onFullScreenChange: ((Bool) -> Void)?

    public init(isHidden: Bool, onFullScreenChange: ((Bool) -> Void)? = nil) {
        self.isHidden = isHidden
        self.onFullScreenChange = onFullScreenChange
    }

    public func makeNSView(context: Context) -> ControllerView {
        let v = ControllerView()
        v.shouldHideToolbar = isHidden
        v.onFullScreenChange = onFullScreenChange
        return v
    }

    public func updateNSView(_ nsView: ControllerView, context: Context) {
        nsView.onFullScreenChange = onFullScreenChange
        guard nsView.shouldHideToolbar != isHidden else { return }
        nsView.shouldHideToolbar = isHidden
        nsView.applyIfNeeded()
    }

    public static func dismantleNSView(_ nsView: ControllerView, coordinator: ()) {
        nsView.teardownObservers()
    }

    public final class ControllerView: NSView {
        var shouldHideToolbar: Bool = false
        var onFullScreenChange: ((Bool) -> Void)?
        nonisolated(unsafe) private var fsObservers: [NSObjectProtocol] = []
        private var isEnteringOrInFullScreen: Bool = false
        private var lastAppliedHidden: Bool?
        private var lastAppliedFS: Bool?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            teardownObservers()
            lastAppliedHidden = nil
            lastAppliedFS = nil
            guard let window else { return }
            let initialFS = window.styleMask.contains(.fullScreen)
            isEnteringOrInFullScreen = initialFS
            onFullScreenChange?(initialFS)

            let nc = NotificationCenter.default
            fsObservers.append(
                nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isEnteringOrInFullScreen = true
                        self.onFullScreenChange?(true)
                        self.applyIfNeeded(force: true)
                    }
                }
            )
            fsObservers.append(
                nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isEnteringOrInFullScreen = true
                        self.onFullScreenChange?(true)
                        self.applyIfNeeded(force: true)
                    }
                }
            )
            fsObservers.append(
                nc.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isEnteringOrInFullScreen = false
                        if let toolbar = self.window?.toolbar, !toolbar.isVisible {
                            toolbar.isVisible = true
                        }
                    }
                }
            )
            fsObservers.append(
                nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isEnteringOrInFullScreen = false
                        self.onFullScreenChange?(false)
                        self.applyIfNeeded(force: true)
                    }
                }
            )
            applyIfNeeded(force: true)
        }

        func teardownObservers() {
            for obs in fsObservers { NotificationCenter.default.removeObserver(obs) }
            fsObservers.removeAll()
        }

        deinit {
            for obs in fsObservers { NotificationCenter.default.removeObserver(obs) }
        }

        func applyIfNeeded(force: Bool = false) {
            guard let window else { return }
            let inFS = isEnteringOrInFullScreen || window.styleMask.contains(.fullScreen)
            if !force && lastAppliedHidden == shouldHideToolbar && lastAppliedFS == inFS {
                return
            }
            lastAppliedHidden = shouldHideToolbar
            lastAppliedFS = inFS

            if inFS {
                if let toolbar = window.toolbar {
                    let wantVisible = !shouldHideToolbar
                    if toolbar.isVisible != wantVisible {
                        toolbar.isVisible = wantVisible
                    }
                }
                return
            }

            if let toolbar = window.toolbar, !toolbar.isVisible {
                toolbar.isVisible = true
            }
            let targetAlpha: CGFloat = shouldHideToolbar ? 0.0 : 1.0
            if let titlebarContainer = window.standardWindowButton(.closeButton)?.superview?.superview {
                hideToolbarAccessories(in: titlebarContainer, hidden: shouldHideToolbar, alpha: targetAlpha)
            }
        }

        private func hideToolbarAccessories(in root: NSView, hidden: Bool, alpha: CGFloat) {
            for sub in root.subviews {
                let className = NSStringFromClass(type(of: sub))
                if className.contains("Toolbar") {
                    sub.alphaValue = alpha
                    sub.isHidden = hidden
                } else {
                    hideToolbarAccessories(in: sub, hidden: hidden, alpha: alpha)
                }
            }
        }
    }
}
