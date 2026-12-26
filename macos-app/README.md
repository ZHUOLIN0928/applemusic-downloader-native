# Apple Music Downloader Native — macOS SwiftUI Client

纯原生 macOS SwiftUI + AppKit 客户端（Apple Silicon `arm64`，目标 macOS 26+），直接复用仓库的 Go 控制服务 `amdl-service` 与 ARM64 Linux 分盘虚拟机（HVF/TCG 加速），无需内置 Chromium 浏览器内核。

## 架构概览

- **`Sources/AMDLCore/`**：零 UI 依赖的 Swift 6 核心库（可独立运行 `swift test`）
  - `Models/`：与 Go 后端 `/api/native/*`、`/api/v1/*` 严格对齐的 `Codable` 契约模型
  - `Service/AMDLServiceProcess.swift`：受控子进程生命周期、64 位十六进制 Token stdin 握手、stdout 就绪回执与 EOF 优雅退出
  - `Service/AMDLClient.swift`：Bearer 鉴权类型安全客户端、错误信封解析与分接口超时控制
  - `Service/LocalHLSProxy.swift`：轻量本地环回 `NWListener` HLS v7 VOD 代理，将 Go 解密后的 fMP4 `init` + `segment/{n}` 无缝桥接至系统原生 `AVPlayer`（支持精确拖动、倍速与系统硬件解码）
  - `Playback/`：`AudioPlayerEngine`（队列、逐字歌词时间追踪、试听回退）与 `NowPlayingBridge`（`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` 媒体键与控制中心联动）
  - `State/`：隔离观察粒度的 `@Observable` 状态域（`AppStore` / `CatalogStore` / `DownloadsStore` / `AuthStore` / `ToastStore`）
- **`Sources/AMDLApp/`**：遵循 Apple 第一方设计语言的 SwiftUI + AppKit 外壳
  - 原生 `NavigationSplitView` + 透明一体化标题栏 + 动态红绿灯安全区避让 + 完整 macOS 菜单栏与快捷键（`⌘1`–`⌘4`、`⌘K`、`⌘[`/`⌘]`、`⌘R`、`⌘L`、`⌘,`）
  - 内容层与功能层分离（Liquid Glass 仅用于顶栏、底部悬浮播放栏与 Toast 胶囊；侧边栏零 Glass-on-Glass；浏览封面网格零逐格阴影）
  - 原生非模态 `Settings` 窗口（`⌘,`）、全窗沉浸式播放页与逐字同步歌词、原生 Apple ID / 2FA / 动态交互登录表
- **`Scripts/check-ui-hygiene.py`**：9 项 Apple UI 卫生与单文件体量门禁
- **`Scripts/build-app.sh`**：编译 SwiftUI Release 二进制 + `darwin/arm64` Go 后端、生成 `AppIcon.icns`、组装 `.app` 与 DMG 并执行不破坏 `bundle.json` 哈希的签名校验

## 本地开发与验证

```bash
# 1. 运行 Apple UI 卫生门禁
python3 macos-app/Scripts/check-ui-hygiene.py

# 2. 运行 Swift 核心单测
swift test --package-path macos-app

# 3. 编译并打包 Release .app 与 DMG（输出至 .artifacts/macos-native/）
bash macos-app/Scripts/build-app.sh --release --dmg

# 4. 如已有通过 CI 构建的 ARM64 Guest 运行环境目录，打包完整可运行镜像：
bash macos-app/Scripts/build-app.sh --release --dmg --runtime-dir .artifacts/mac/resources
```
