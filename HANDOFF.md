# 私人助手 iOS 版开发 Handoff

更新：2026-12-17
接手方：Code（在 Windows 上无 Mac 环境继续）

> 本文档给接手的开发看：已完成什么、当前状态、怎么在无 Mac 的 Windows 上继续编译/测试/安装、还有什么没做。

---

## 1. 目标与背景

- 把 `D:\code\private-agent-android`（Kotlin / Jetpack Compose，**当前 0.4.2**，versionCode 6）的功能完整移植到原生 iOS SwiftUI 应用。
- 用户要求：
  1. 安卓版和苹果版**内容功能完全相同**；
  2. **UI 动画完全一样**（时长、曲线、顺序、布局数值对齐 Android）；
  3. 新增 iOS 独特适配的震动（CoreHaptics）。
- 用户没有 Mac、没有付费 Apple Developer 账号（**免费 Apple ID**）。
- 已与用户确认：iOS 最低 **17.0**；GitHub 仓库 **公开** `N21-Dev/private-agent-ios`；文件查看器用系统 QuickLook（用户说“你自己决定”）；文档查看器、本地预览等细节按 Android 对齐。

## 2. 生产环境（NAS 后端）

- iOS App 是**纯前端**，不直连 SQLite、不含任何密钥，所有数据来自 NAS 端 HTTPS API。
- NAS 服务：`nas-agent/agent/api.py`，反向代理到 NAS 本机 `127.0.0.1:8790`。
- 家庭局域网内地址：**`https://192.168.168.228:8791`**
- 鉴权：`Authorization: Bearer <设备令牌>`；设备令牌由 NAS 的 `api.tokens` 或 `NAS_AGENT_API_TOKENS` 配置，每个设备一个独立令牌，**不要用 Telegram Bot Token**。
- 状态接口：`GET /v1/health` 返回 `{"status":"ok"}`。
- API 契约以 `D:\code\private-agent-android\docs\API.md` 为准（v1，含 0.4 可选字段 `steps`、`elapsed_seconds`、`status`、`model_options`）。iOS 端实现全部按此契约（`PrivateAgent/Core/AgentApi.swift`）。
- 当前服务返回「工具阶段 + 耗时」，`summary` 可能为空；客户端只有 `summary` 非空才开放二级展开（iOS 已实现）。
- **局域网证书注意**：Android 0.4.2 对 `192.168.168.228` 信任打包的 `nas_lan.crt`（见 `private-agent-android/app/src/main/res/xml/network_security_config.xml`），其他 HTTPS 主机走系统信任链。**iOS 版本目前还没把这个自签/局域网证书打进 App，也没有 ATS 例外**——这是接手后必须补的一项：
  - 需要把 `nas_lan.crt`（或 CA）作为 `URLSession` 的 `serverTrustManager` / `URLSessionDelegate` 信任锚，或改成系统信任链；
  - 确认 `Info.plist` 的 ATS 设置允许该局域网地址（Android 用 network security config 实现，iOS 对应 `NSAllowsArbitraryLoads` 之外的 `NSExceptionDomains` 或自定义信任评估）；
  - Android 原证书文件在仓库中搜索 `nas_lan`（`res/raw/nas_lan` 在 Android manifest 被引用，实际文件如未随仓库提交请向用户/NAS 端索取）。
- 通知：没有服务端推送，客户端前台每 3 秒轮询 + iOS `BGAppRefreshTask`（15 分钟）后台同步；后台任务标识 `dev.xiaoyn.privateagent.refresh`，已写入 `Info.plist` 的 `BGTaskSchedulerPermittedIdentifiers` 并在 `PrivateAgentApp.init` 注册。

## 3. GitHub 编译环境（无 Mac 的 CI）

- 本地仓库：`D:\code\private-agent-ios\`（独立 git 仓库，`main` 分支；主仓库 `D:\code\.gitignore` 已忽略 `private-agent-ios/`）。
- 远程：`https://github.com/N21-Dev/private-agent-ios.git`（**公开**仓库，免费 macOS runner 不限时长）。
- 认证：本机 Git Credential Manager 已配置 `credential.username = N21-Dev`；直接 `git push` 即可。
  - 之前用户给过一个 GitHub PAT（fine-grained，属于 N21-Dev），**它曾发在聊天记录里，建议废弃/轮换**；不要把它写进任何仓库文件。
- 工程生成：用 **XcodeGen**（`project.yml` 在仓库根；`.xcodeproj` 不入库，CI 里 `brew install xcodegen && xcodegen generate` 现生成）。Xcode 版本为 macos-latest 的 Xcode 26.x（日志显示 `/Applications/Xcode_26.6.app`）。
- CI 文件：`.github/workflows/ios-build.yml`，流程：
  1. checkout
  2. `brew install xcodegen`
  3. `xcodegen generate`
  4. 动态选择可用 iPhone 模拟器（`xcrun simctl list devices available -j`，Python 单行过滤 iOS + iPhone）
  5. `xcodebuild test -project PrivateAgent.xcodeproj -scheme PrivateAgent -destination "platform=iOS Simulator,id=<UDID>" CODE_SIGNING_ALLOWED=NO ...`（单元测试）
  6. `xcodebuild archive -project PrivateAgent.xcodeproj -scheme PrivateAgent -configuration Release -destination 'generic/platform=iOS' -archivePath build/PrivateAgent.xcarchive MARKETING_VERSION=0.4.1 CURRENT_PROJECT_VERSION=${{ github.run_number }} CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`
  7. 打包 `Payload/PrivateAgent.app` → `PrivateAgent-unsigned.ipa`，`file` 校验含 `arm64`
  8. 上传 artifact `PrivateAgent-unsigned-ipa`（保留 14 天）；失败时额外上传 `test.log`/`build.log` 为 `logs` artifact。
- **当前状态（截至交接）**：
  - 第 1 次运行（run 50051418581，sha 35c4ced）失败：`xcodebuild: error: Unable to find a device matching ... iPhone 16`（模拟器名字不存在），已通过动态选模拟器修复。
  - 第 2 次运行（run 50052025082，sha 3bbbe16）失败：workflow YAML 缩进写坏（Python 多行脚本在 `run: |` 中未缩进，YAML 解析失败，0 jobs），已改为单行 Python 修复（sha c369314，`yaml.safe_load` 本地校验通过）。
  - 第 3 次运行 **run 50052368613（sha c369314）仍处于 `queued`**，尚未编译/跑测试。接手后第一步就是盯这个 run，日志下载：
    - 失败时在 Actions 页面下载 `logs` artifact，或 `GET /repos/N21-Dev/private-agent-ios/actions/jobs/{job_id}/logs`。
- 预期接下来大概率会有 **Swift 编译错误**需要修（本次代码是在 Windows 上手写、未编译过：约 30 个 Swift 文件 / 5478 行 + 3 个测试文件 / 144 行）。已知可能有问题的点：
  - 某些 `Task { }` 闭包对 `@MainActor` 属性的显式 `self`/`await` 捕获；
  - `@StateObject private var voice` 与 `VoiceController` 的 `@MainActor` 初始化；
  - `BrowserView.swift` 中 `WebBox` 的隔离与 `WKNavigationDelegate` 回调线程；
  - `PrivateAgentApp` 里 `@StateObject` 与 `.sheet(item:)` 绑定；
  - `DocumentViewer` 中 `@State private var stagedURL` 声明位置与 `stage(limit:)`；
  - `Composer.swift` 的 `VoicePermissionPrompt(voice:)`、`FocusState` 用法；
  - `LocationFixer` 的 `CLLocationManager` 初始化顺序、`requestLocation` 与超时任务；
  - `AgentStore` 中 `runAction` 里 `Task { [weak self] ... }` 与 async 闭包捕获。
  - 这些是审查时标记的风险项，不一定是错误，按 CI 日志逐个修即可。

## 4. 签名和安装工具（Windows 端）

- **Sideloadly** 已安装：`C:\Users\xiao\AppData\Local\Sideloadly\sideloadly.exe`（v0.80，含 `sideloadlydaemon.exe`），桌面有快捷方式；已登录用户 Apple ID（`xiaoyuan0221@icloud.com`，剩余 10 个 App ID 名额）。
- **Apple 设备驱动**：Apple Mobile Device Service 已在运行；USB 连接 iPhone 后 Windows 能识别（`VID_05AC&PID_12A8`）。
- **免费 Apple ID 的硬限制**：
  - App 7 天有效，过期后重跑 Sideloadly 用同一个未签名 IPA 重新签名安装即可（CI 产物保留 14 天，过期重新 push/触发构建）。
  - 每台设备最多 3 个自签 App。
  - 不能用 Push Notifications、App Groups、iCloud 等需要付费账号的能力。本 App 用轮询 + 本地通知，无影响。
  - iPhone 需 iOS 16+ 并开启「开发者模式」；首次安装后在「设置 → 通用 → VPN与设备管理」信任开发者证书。
- **安装步骤**：
  1. GitHub Actions 下载 `PrivateAgent-unsigned-ipa` artifact，解压得到 `PrivateAgent-unsigned.ipa`。
  2. iPhone USB 连接 Windows，解锁并点「信任」。
  3. 打开 Sideloadly → 拖入 IPA → 选择设备「XiaoYN的iPhone」→ Apple ID 已填 → 点 **Start**。
  4. 首次可能弹出 Apple ID 密码/二次验证码输入框，按提示完成。
  5. 安装完成后到手机桌面找「私人助手」，若提示未受信任开发者，去 设置 → 通用 → VPN与设备管理 → 信任。
- **注意**：Sideloadly 没有可用的无头/CLI 模式，签名和安装必须走它的图形界面（已实测：CLI 只有 Qt 的 `--help/--version` 且被当成 IPA 路径；本地 `127.0.0.1:28811` 是内部 IPC，不可作为稳定接口）。可以用 Windows UI 自动化（鼠标点击）辅助，但不要假设有 CLI。
- 之前做过一次最小链路验证（Hello World），确认了「GitHub Actions 无签名 IPA → Sideloadly → iPhone」整条路是通的，相关测试产物已按用户要求删除；Sideloadly 保留。

## 5. 代码结构与对齐关系

```
D:\code\private-agent-ios\
  project.yml                          # XcodeGen 工程描述（bundle id dev.xiaoyn.privateagent，iOS 17.0，版本 0.4.1，CURRENT_PROJECT_VERSION 用 CI run_number）
  PrivateAgent/
    App/
      PrivateAgentApp.swift            # @main，BGTask 注册，sheet 路由（浏览器/文档/文件选择）
      RootView.swift                   # 根布局：宽屏双栏(左300pt+分隔线+右740pt)；抽屉(width clamp 240..360，聊天页可手势)；Header；侧栏 History；页面切换动画 AnimatedPageHost（进入 slide 1/5 + fade，290/205；离开 slide 1/10 + fade，200/145）
      Theme.swift                      # 颜色（day/night 与 Design.kt 完全一致）、字号、圆角、动画参数 AppMotion
      Mark.swift                       # 渐变 Logo（SwiftUI Canvas 复刻 assistant_mark.xml 三条贝塞尔曲线+三组渐变）；AppIcon SF Symbols 映射
      PageContent.swift                # 查看器路由 ViewerRouter（浏览器/文档/轻提示 toast）
    Core/
      Models.swift                     # 模型、statusName、validModel、latestReply、parseMessage、PresetsStore(UserDefaults key models_store)、Endpoint.normalize/webAddress、MessageLocation、outgoingText
      AgentApi.swift                   # URLSession，禁重定向(delegate 返回 nil)，10s/20s 超时，Bearer，错误文本 "HTTP n: detail"
      AgentStore.swift                 # 对应 Android AgentViewModel（@MainActor ObservableObject）
      ConnectionStore.swift            # Keychain 存 token(kSecAttrAccessibleWhenUnlockedThisDeviceOnly)，UserDefaults 存 url
      Samples.swift                    # 本地预览 3 个示例会话（与 Android Samples.kt 文案一致）
      Timeline.swift                   # timelineOf 解析（复刻 commonmark 语义的轻量实现）
    Features/
      Chat/ChatPage.swift              # 聊天页、消息列表、EmptyChat、UserBubble、AnswerView、TimelineAnswerView/Rail
      Chat/Composer.swift              # 输入区（More 菜单、ModelPicker、发送按钮 spring(0.65,540) 缩放 0.92、聚焦边框色、compact 布局）
      Chat/MarkdownView.swift          # 轻量 Markdown（标题/粗体/斜体/代码/链接/列表/引用/分隔线；链接交给 ViewerRouter 仅 HTTPS）
      Chat/RunDetails.swift            # RunHeaderView、Chevron spring(0.82,460)、Reveal spring(0.90,435) + fade 165/185/120、StepRowView
      Agents/WorkPage.swift            # 子助手页、连接页、模型管理页（ModelEditor）
      Alerts/Alerts.swift              # ReplyAlerts（UNUserNotificationCenter + BGAppRefreshTask）与 performRefresh
      Alerts/AlertsPage.swift          # 通知设置页
      Haptics/Haptics.swift            # Pulse 包络与 Android 相同；CoreHaptics 瞬态序列（intensity+sharpness）、回退 UIImpact/UINotification；可调力度/时长/锐度；HapticPage、TuningView
      Location/LocationDialog.swift    # CoreLocation 单次粗定位(kCLLocationAccuracyKilometer)、15s 超时、状态机同 Android
      Voice/Voice.swift                # SFSpeechRecognizer(zh-CN) + AVAudioEngine，60s 自动结束、5s 后取消，权限弹窗
      Viewer/BrowserView.swift         # WKWebView 仅 HTTPS、禁混合内容、地址栏/Circle、前进后退刷新外部打开；BrowserScreen
      Viewer/DocumentViewer.swift      # QuickLook 预览 PDF/DOCX，文本/Markdown 自渲染；大小限制 48MB/20MB/512KB；文档选择器
    Shared/Components.swift            # ToolButton(按压 spring 0.68/700)、ToggleRowView(spring 0.8/600，49×30 轨道，24 滑块位移19)、MenuRowView、SectionLabelView、LabeledField、PrimaryButton、TextActionButton、DialogShell/PromptDialog/ConfirmDialog、DropdownItem、SnackbarOverlay、ShareSheet
    Info.plist                         # 权限文案：麦克风/语音识别/定位；UIBackgroundModes fetch；BGTaskSchedulerPermittedIdentifiers；屏幕方向竖+横
    Assets.xcassets/                   # AppIcon（由 Mark 路径生成的 1024 图）、Riverside/riverside.jpg（由 Android webp 转）
  PrivateAgentTests/                   # TimelineTests、MessageLocationTests、ClientFeaturesTests（对应 Android 三个测试 + 新增 parseMessage 等）
```

- Android 0.4.2 相对于 0.4.1 的改动（iOS 代码写于 0.4.1 时期，**需同步**）：
  1. `latestReply()` 和新增的 `hasNewReply(before, latest)` 用来判断「已完成回复是否更新」，替代原来比较 `messages.last()`；iOS 的 `AgentStore.refresh(quiet:)` 目前还是按 0.4.1 的 `latest.role == "assistant" && latest.id != before.id`，应改成先记录 `latestReply()`，判断 `hasNewReply`，同时 `AgentStore` 中还需把 `hasNewReply` 加到 `Models.swift` 的 `Array where Element == AgentMessage` 扩展。
  2. 聊天页「自动跟随最新消息」逻辑重写：`followLatest` 状态（非预览默认 true），用户上翻后 `isScrollInProgress` 结束时把 `followLatest = !canScrollForward`；只有 `followLatest && !isScrollInProgress && !typingOnly` 时才滚动；发送时 `followLatest = true`。iOS 的 `MessageList`/`ChatPage` 目前是简化的 LazyVStack + 滚动逻辑，需要按这个语义补齐（iOS 里用 ScrollView + GeometryReader 判断是否在底部）。
  3. 键盘/输入法：Android 有 `WindowInsets.isImeVisible` 隐藏底部开关行，iOS 用 `KeyboardState` 通知已有；`typingOnly` 高度 < 180 的紧凑逻辑 iOS 已有。
  4. 其他 Android 0.4.2 改动（Network Security Config 局域网证书、README）见上文第 2 节。
- 与 Android 的细节差异（有意为之，记录备查）：
  - 触感的「频率 Hz」在 iOS 上不存在，改为「锐度 sharpness 0–100%」；其余力度 15–100%、时长 30–150ms 与 Android 一致；5 种脉冲包络（TICK/OPEN/CLOSE/DONE/ERROR）与静默收尾一致。
  - 文件查看器用 QuickLook（PDF/DOCX）替代 Android 的 PdfRenderer 自绘和 docx 解析。
  - 分享用 `UIActivityViewController`（ShareSheet），Toast 用 View 内轻提示（Snackbar 文案来自 `ViewerRouter.showToast`）。
  - 文档大小限制保留（PDF 48MB、DOCX 20MB、文本 512KB）。
  - 侧栏底部「操作触感」开关与「连接设置」在键盘不可见时显示（`KeyboardState` 实现）。
  - 通知权限：iOS 首开回复通知时请求 `UNUserNotificationCenter` 授权；测试通知 0.1s 后触发。

## 6. 接下来要做的事（优先级）

1. **盯 CI 第 3 次运行**（run 50052368613 / sha c369314）：看 `xcodebuild test` 是否通过、`Archive` 是否成功；失败就下载日志修 Swift 编译错误并 push（每次 push 自动触发），直到 Actions 绿并产出 `PrivateAgent-unsigned-ipa`。
2. **校验 IPA 内容**：下载 artifact 解压，确认 `Payload/PrivateAgent.app/PrivateAgent` 是 arm64 Mach-O、`Info.plist` 的 bundle id = `dev.xiaoyn.privateagent`、版本 0.4.1、最低 iOS 17.0、包含 `BGTaskSchedulerPermittedIdentifiers`。
3. **补 iOS 局域网证书信任**（见第 2 节）：把 `nas_lan.crt` 打进 App / 配置 URLSession 信任锚，让 `https://192.168.168.228:8791` 可连；这是连接 NAS 的必要条件（或向用户确认是否改用系统信任证书）。
4. **对齐 Android 0.4.2 行为**（见第 5 节末尾的 1、2 两条）：`hasNewReply`、`followLatest` 自动跟随逻辑。
5. **补齐/完善单元测试**：`PrivateAgentTests` 已含 Timeline/MessageLocation/ClientFeatures；按需补 Markdown 解析、`hasNewReply`、Endpoint.normalize 等。
6. **真机验证**：Sideloadly 安装（见第 4 节）；用户操作或 UI 自动化；验证本地预览、连接 NAS、发送消息、子助手、通知、触感页、语音（需真机麦克风）、定位、浏览器、文件查看器。
7. **收尾**：更新 `private-agent-ios/README.md`（构建/安装/与 Android 对齐说明）；把本次设计与计划文档保留在主仓库 `docs/superpowers/`；如用完测试产物按用户习惯清理临时文件。

## 7. 给接手者的提醒

- 用户偏好：先访谈/确认再动手、不要乱动无关文件、测试产物用完要删、部署与本地 git 操作可以自主决定。
- 主仓库 `D:\code` 是本地 git，仅用于回滚；`private-agent-ios/` 是独立仓库，改动后记得在该仓库内 commit + push。
- Windows 上无法编译 Swift；一切以 GitHub Actions 结果为准，本地只能做静态检查（如 `python -c "import yaml; yaml.safe_load(...)"` 校验 workflow）。
- 当前 CI 第 3 次运行还没跑完是因为 runner 排队（前两次成功拿到 runner 后都很快结束）；若长时间 queued 属 GitHub 免费 macOS runner 排队，不是配置错误。
- 不要再次把 GitHub token 写到仓库或文档里；token 轮换由用户决定。
