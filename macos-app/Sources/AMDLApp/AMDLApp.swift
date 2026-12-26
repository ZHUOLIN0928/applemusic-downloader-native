import AMDLCore
import AppKit
import SwiftUI

@MainActor
final class AMDLAppDelegate: NSObject, NSApplicationDelegate {
    var store: AppStore?
    private var spaceKeyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        installSpaceKeyMonitor()
    }

    private func installSpaceKeyMonitor() {
        guard spaceKeyMonitor == nil else { return }
        spaceKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  event.keyCode == 49,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  let store = self.store,
                  store.player.currentTrack != nil,
                  let keyWindow = NSApp.keyWindow,
                  keyWindow.attachedSheet == nil else {
                return event
            }
            let responder = keyWindow.firstResponder
            if responder is NSTextView || responder is NSTextField {
                return event
            }
            store.player.togglePlayPause()
            return nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in NSApp.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
                break
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let monitor = spaceKeyMonitor {
            NSEvent.removeMonitor(monitor)
            spaceKeyMonitor = nil
        }
        guard let store else { return .terminateNow }
        Task { @MainActor in
            await store.shutdown()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct AMDLApp: App {
    @NSApplicationDelegateAdaptor(AMDLAppDelegate.self) private var appDelegate
    @ViewState private var store = AppStore()

    private var repeatMenuLabel: String {
        switch store.player.repeatMode {
        case .off: return "循环模式：关闭"
        case .all: return "循环模式：列表循环"
        case .one: return "循环模式：单曲循环"
        }
    }

    private var preferredScheme: ColorScheme? {
        switch store.appearanceMode {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var body: some Scene {
        Window("Apple Music 下载器", id: "main") {
            MainShellView(store: store)
                .frame(minWidth: 1080, minHeight: 700)
                .preferredColorScheme(preferredScheme)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1440, height: 920)
        .commands {
            SidebarCommands()

            CommandMenu("导航") {
                Button("主页") { store.catalog.selectSection(.home) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("新发现") { store.catalog.selectSection(.discover) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("我的歌单") { store.catalog.selectSection(.library) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("下载任务") { store.catalog.selectSection(.downloads) }
                    .keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("搜索音乐") { store.catalog.selectSection(.search) }
                    .keyboardShortcut("k", modifiers: .command)
                Button("返回上一页") { Task { await store.catalog.goBack() } }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!store.catalog.canGoBack)
                Button("前进") { Task { await store.catalog.goForward() } }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!store.catalog.canGoForward)
                Divider()
                Button("刷新目录") { Task { await store.catalog.refreshCurrent() } }
                    .keyboardShortcut("r", modifiers: .command)
            }

            CommandMenu("控制") {
                Button(store.player.isPlaying ? "暂停" : "播放") {
                    store.player.togglePlayPause()
                }
                .keyboardShortcut(.space, modifiers: [.option])
                .disabled(store.player.currentTrack == nil)

                Button("下一首") {
                    store.player.nextTrack()
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(store.player.queue.isEmpty)

                Button("上一首") {
                    store.player.previousTrack()
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(store.player.queue.isEmpty)

                Divider()

                Button(store.player.isShuffleEnabled ? "关闭随机播放" : "随机播放") {
                    store.player.toggleShuffle()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Button(repeatMenuLabel) {
                    store.player.cycleRepeatMode()
                }
                .keyboardShortcut("r", modifiers: [.command, .option])

                Divider()

                Button(store.player.isExpandedNowPlaying ? "收起播放页" : "展开播放页与歌词") {
                    store.player.isExpandedNowPlaying.toggle()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(store.player.currentTrack == nil)

                Button(store.player.isMuted ? "取消静音" : "静音") {
                    store.player.toggleMute()
                }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            }

            CommandMenu("账号") {
                Button("登录 Apple Music…") {
                    store.auth.showLoginSheet = true
                }
                Button("重新验证会话") {
                    Task { await store.auth.recheck() }
                }
                Divider()
                Button("退出登录") {
                    Task { await store.auth.signOut() }
                }
                .disabled(!store.auth.snapshot.isAuthenticated)
            }
        }

        Settings {
            SettingsWindowView(store: store)
                .frame(minWidth: 820, minHeight: 580)
                .preferredColorScheme(preferredScheme)
        }
    }
}
