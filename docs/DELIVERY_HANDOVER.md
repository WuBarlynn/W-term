# W Term 完整交接文档（给后续 AI / 开发者）

> 1.1.67 之后的任务请从 [Grok 交接入口](GROK_HANDOFF.md) 开始。首批处理内置 AI 自动审批、停止等待和跨连接操作归属。本文保留发布与平台交接记录。

> 更新日期：2027-01-02
> 仓库：`WuBarlynn/W-term`（公开 MIT 项目）
> 当前版本：**1.1.68 (201)**
> 最新已发布 Release：https://github.com/WuBarlynn/W-term/releases/tag/v1.1.68
> 默认分支：`main`（`f9bc3435ae44db035651f840543ce1e439e14f69`，标签 `v1.1.68`）

本文档用于冷启动交接。开始修改前，请同时阅读：

- [STATUS.md](STATUS.md)：完整开发/发布/验证时间线（最新记录在顶部）
- [CLOUDTERM_FEATURE_AUDIT.md](CLOUDTERM_FEATURE_AUDIT.md)：功能审计与未完成项
- [DEVELOPMENT_ROADMAP_1.1.md](DEVELOPMENT_ROADMAP_1.1.md)：演进记录
- [MCP.md](MCP.md)：MCP 服务端点、工具、确认协议、无需审批模式与安全边界
- [EXTERNAL_SSH_LINKS.md](EXTERNAL_SSH_LINKS.md)：外部 SSH 链接协议
- [MACOS_SIGNING.md](MACOS_SIGNING.md)：macOS 自签名、CI Secret、更新隔离与钥匙串单容器
- [RELEASE_NOTES_1.1.67.md](RELEASE_NOTES_1.1.67.md)：当前版本说明

---

## 1. 当前状态速览

| 项目 | 状态 |
|---|---|
| 当前版本 | 1.1.68 (201) |
| 当前 Release | [v1.1.68](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.68) |
| 主分支最终 CI | [53284047002](https://github.com/WuBarlynn/W-term/actions/runs/53284047002)：`f9bc343` 上 validate、windows、android、linux x64/arm64 的 job `conclusion` 均为 `success`；apple-release 与 publish 在非标签推送中为 `skipped` |
| 标签工作流 | [53287204331](https://github.com/WuBarlynn/W-term/actions/runs/53287204331) 自动发布 v1.1.68；`publish` 的 `conclusion` 为 `success`。CI 因缺少 macOS 签名 Secret 使用临时证书。产物核验见 `docs/GROK_HANDOFF_AFTER_PLAN.md` |
| Flutter 测试 | 全量 **596 项通过**，`flutter analyze` 无问题 |
| Rust 核心 | 结构化命令结果；`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings`、`scripts/test-core.sh` 通过，基线 **134 passed / 21 ignored** |
| 版本常量 | `pubspec.yaml` `1.1.68+201`，`lib/app/update_checker.dart` `appVersion='1.1.68'` / `appBuild='201'`，README/STATUS/审计/路线图同步 |
| 平台产物 | macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE/Portable ZIP、Android 通用 APK（固定签名）、Ubuntu 24.04 Linux x64/arm64 tar.gz |
| 本地未跟踪文件 | `docs/DEEPSEEK_OPTIMIZATION_HANDOFF.md`、`docs/DEEPSEEK_REVIEW_1.1.63.md`、`docs/reviews/`、`ios/Podfile*`、`macos/Podfile*`（**不要提交**） |
| 已知运行环境 | 本机 macOS arm64，项目 `.toolchains/` 内有 Flutter 3.47.4 / Dart 3.13.3 / Rust 1.98.1；GitHub Actions 使用 `macos-15`、Ubuntu 24.04 x64/arm64 |

### 最近版本

- **1.1.68 (201)**：内置 AI 审批给出原因并在设置加载完成前禁止保存；停止立即交还输入；请求绑定发起连接；追问、历史范围、上下文快照、结构化工具结果、侧栏隔离、自动同步写入和单文件下载失败提示一并落地。
- **1.1.67 (200)**：AI 对话历史改为按主机绑定（`host`/`hostName`），面板、历史列表、自动选中、新建、导入与切换窗格都只使用当前主机的对话；旧版无绑定对话首次打开时归属当前主机，其他主机不再看到。
- **1.1.66 (199)**：按 1.1.65 复核修复横屏键盘下的手机有效行数、窄分屏工具栏溢出、面板归属与首次收起、深链接新建语义、代理重试丢修改与安全容器类型校验，并修复 GitHub 同步在提交历史超过 64 条时的核对失败。
- **1.1.65 (198)**：按 1.1.63 复核补齐手机第二行尺寸与分隔（横屏第一行 38、第二行 44，低对比分隔线，36–38 触控区）、降低标签拖动图标视觉权重，并新增 10 次聚焦/右栏开关循环回归。
- **1.1.64 (197)**：按 1.1.63 增量复核完成手机排版与状态保持（聚焦/面板/旋转不重建终端、横屏主机抽屉、第二行工具栏与横屏快捷键、手机终端边距 12→6、AI/MCP 记录收进第二行），并修复广播确认期间成员变化、macOS 单容器未知版本/损坏保护、`wterm://connect` 预填误判、主机编辑三方合并与代理绑定重试、空文件夹原子追加、MCP 有界读取与连接等待超时取消。
- **1.1.63 (196)**：macOS 新增 `WTermSecureStorage`，将约 7 个 `flutter_secure_storage_service` 钥匙串旧项惰性迁移并合并为单个 `W Term 安全存储` 容器项，减少每次更新后的连续钥匙串授权弹窗。
- **1.1.62 (195)**：修复 macOS 更新 DMG 继承 `com.apple.quarantine` 及每次替换新临时证书导致 Gatekeeper 拒绝打开；CI 支持稳定 macOS 签名证书 Secret 与证书指纹校验；终端新增 AI/MCP 执行记录浮层；移除右上角普通后台终端快捷按钮（保留 MCP 后台终端入口）。
- **1.1.61 (194)**：MCP 危险操作确认改为返回一次性 `confirmation_token` 给调用方 AI 向用户确认后重试；新增持久化无需审批模式；MCP 扩展至 46 个工具与 prompts；新增 `ssh://`、Xshell、iTerm2 外部 SSH 链接解析与一次性凭据临时连接；macOS/Windows/Linux 协议注册。
- **1.1.60 (193)**：本地 MCP Server（Streamable HTTP `/mcp` + SSE `/sse`）、当前窗口终端读取、后台 MCP AI 终端、顶部 MCP 后台终端按钮与前台接管（同一会话 ID/连接/缓冲保持）。
- **1.1.59 (192)**：检查更新 GitHub API 403/429 回退到 `releases.atom` + `expanded_assets` HTML，暂缓 API 30 分钟。
- **1.1.58 (191)**：顶部栏空白清理、AI Markdown、AI 配置跨平台共享同步、SQLCipher `conversations` 历史与 8 分片 `ai-history-*` 兼容同步。
- **1.1.57 (190)**：AI Enter 发送/去命令气泡/`reasoning_content` 回传；tmux 解析/新建修复；后台终端未读红点；系统监控渐进刷新/百分比/网卡对齐/过滤 `ps` 误报；侧栏拉手样式精简。

更早历史见 `docs/STATUS.md`（含 1.1.0–1.1.67 每次发布 CI/标签工作流链接与附件验证结果）。

---

## 2. 用户偏好与硬性约束（必须遵守）

### 工作方式

- 用户要求**直接执行实现**，不要只给建议或长篇讨论；中文回复；根因修复而非表面规避。
- 用户要求完整文档同步；每个功能轮次通常包含：修改、测试、更新 README/STATUS/审计/路线图/Release Notes、提交并推送、验证发布。
- **发布流程**：先把代码与文档推到 `main`，证明 `main` CI 全绿，再打 `v<version>` 标签；监控标签工作流与附件；下载 Release 附件复核 SHA256/版本/签名；把 Release 证据写回 `docs/STATUS.md` 和本交接文档/发布说明并推送，等待最终文档提交 CI 全绿。
- 本地测试/构建会修改或生成 `ios/Podfile*`、`macos/Podfile*`、`ios/Flutter/*.xcconfig`、`macos/Flutter/*.xcconfig`、`*/Runner.xcodeproj/project.pbxproj`、`*/Runner.xcworkspace/contents.xcworkspacedata`、`analysis_options.yaml`；**提交前 revert 这些生成改动**，不要提交 Podfile/xcconfig/pbxproj。
- 不要提交未跟踪的用户文件：`docs/DEEPSEEK_OPTIMIZATION_HANDOFF.md`、`docs/reviews/`、`ios/Podfile*`、`macos/Podfile*`。提交前检查 `git status`，只 `git add` 明确文件。

### 安全边界

- 仓库公开：**绝不提交**真实私钥、SSH 密码、API Key、代理密码、同步令牌、恢复码、Android keystore、macOS 签名私钥/密码或真实业务主机配置。
- 自动化测试/验证只能使用隔离夹具、临时目录、合成凭据；**不要连接真实业务 SSH / GitHub / 保险库数据**。
- 首次连接未知服务器指纹必须在 W Term 界面由用户确认；指纹变化默认阻断；不自动信任新指纹。
- 代理配置失败不得回退直连；同步不得强制推送或删除未知远端结果；恢复历史以新提交写入。
- **同步范围仅 GitHub 私有仓库端到端加密同步**；用户已明确延期 Cloud Term 云账号、团队/组织共享与权限、SSH 公钥目录、审计日志、多端在线状态、Gist/S3 等其他同步后端、Web 端。不要自行开启这些模块。
- 不要向终端自动发送 shell 探测/钩子命令；目录跟随依赖被动解析提示符/OSC 7，不要重新引入自动注入。
- 保留原生控件与手势（macOS AppKit 窗口/红绿灯/拖动、原生 `Scaffold.drawer`、系统分享面板、Android SAF、Windows 原生输入）；不要合并或删减顶部两个栏，不浪费垂直空间。
- 标签/主机单击与拖动必须即时响应；隐藏标签停止光标闪烁、状态采样与不必要重绘；分屏线使用终端主题配色。
- 右上角**普通后台终端快捷按钮已按用户要求删除**（`top-background-terminal-button`）；保留 `top-mcp-background-button` 用于 MCP 后台终端列表/接管。不要再加回普通按钮。

---

## 3. 技术栈、架构与平台

- **UI**：Flutter 3.47.4 / Dart 3.13.3；终端渲染使用本地 fork `third_party/xterm`（版本 4.0.0），ZMODEM 使用 `third_party/zmodem`。
- **原生核心**：Rust 1.98.1（`rust/`），通过 `flutter_rust_bridge` 2.13.0 生成 `lib/src/rust/`；修改 `rust/src/api/` 后需运行 `flutter_rust_bridge_codegen generate` 并同时提交 Rust 与生成绑定。
- **持久化**：SQLCipher 保险库（`rust/src/api/vault.rs`，`lib/app/vault_store.dart`）；JSON 设置/布局文件；macOS 钥匙串通过 `flutter_secure_storage` 经 `WTermSecureStorage` 封装。
- **同步**：GitHub 私有仓库中单个 AES-GCM 加密快照 `wterm-packet.json`；按记录 3-way merge + tombstone；AI 配置作为共享 `settings/ai` profile；AI 对话按 8 分片 `ai-history-0..7` 兼容写入 settings（约 2 MiB 上限），保留旧客户端校验兼容；详情见 `docs/SYNC*.md`。
- **平台**：macOS arm64 + Intel（自签名 DMG）；iOS/iPadOS 未签名 IPA；Windows x64（Inno Setup + portable ZIP）；Android 通用 APK（1.1.21 起固定 release 签名）；Ubuntu 24.04 Linux x64/arm64 tar.gz。
- **Linux 特性边界**：保留系统标题栏与系统输入法，不支持自动切英文与全局显示快捷键；外部 SSH 链接在 Linux 当前为非单实例启动（新进程/窗口）。Windows 外部链接转发到已运行实例；macOS 由系统 URL Scheme 分发。

### 关键目录

| 路径 | 说明 |
|---|---|
| `lib/main.dart` | 入口、Rust 初始化、设置/字体/外观加载、深链接与托盘 |
| `lib/app/workspace.dart` | 工作区核心：标签/分屏/布局/连接与会话、侧栏、MCP bridge、外部 SSH 连接、更新 UI、AI/MCP/终端命令协调 |
| `lib/app/terminal_session.dart` | 会话输出/输入、Rust 连接生命周期、命令追踪、目录通知、缓冲文本读取 `readBufferText(tail/visibleOnly)`、交接/离线/本地会话 |
| `lib/app/background_terminal.dart` | 共享后台命令通道 `BackgroundTerminal`（`run`/`entriesFor`/`countFor`/`unreadFor`/`markSeen`/`clear`；最多 100 条/连接；执行 `native.runCommand`） |
| `lib/features/terminal_command_overlay.dart` | 终端右上角可折叠 **AI / MCP 执行记录** 浮层（来源、命令、状态、输出预览、隐藏、打开后台面板） |
| `lib/app/secure_store.dart` | `WTermSecureStorage extends FlutterSecureStorage`：macOS 单钥匙串容器 `wterm.secure-container.v1`（service `W Term 安全存储`），旧键惰性迁移，其他平台委托原实现 |
| `lib/app/mcp_server.dart` | 本地 MCP Server（Streamable HTTP/SSE、46 工具、资源、prompts、Bearer 认证、确认令牌、无需审批模式、回环监听） |
| `lib/app/deep_links.dart` | `wterm://connect`、`ssh://`、Xshell、iTerm2 解析、一次性凭据模型、桌面启动参数 |
| `lib/app/update_checker.dart` | 更新 API + Atom/expanded_assets 回退、下载/校验、`clearMacUpdateQuarantine`、`appVersion/appBuild` |
| `lib/features/terminal_pane.dart` | 终端视图、工具栏、路径预览、提示符目录解析调度、状态/信息栏、AI/MCP 浮层接入 |
| `lib/features/files_pane.dart` | SFTP 浏览/上传/下载/编辑/预览/分享、目录跟随 |
| `lib/features/right_sidebar.dart` | 统一右侧栏状态 `SidePanelState` 与悬浮拉手 `SidePanelFloatingToggle` |
| `lib/features/background_terminal_panel.dart` | 右侧后台终端面板（手动/后台记录，来源标签，未读） |
| `lib/features/mcp_background_dialog.dart` | MCP 后台终端列表弹窗（700ms 刷新、打开到前台/关闭/连接信息；预览含最近 AI/MCP 命令） |
| `lib/features/ai_assistant_dialog.dart` / `lib/app/ai_assistant.dart` | AI 面板、SSE 流、工具调用、Markdown、历史、执行审批、预设/配置 |
| `lib/app/ai_history.dart` | AI 对话模型、归一化、8 分片同步编解码、JSON 导入导出 |
| `lib/app/host_store.dart` / `vault_store.dart` | 主机/文件夹/身份存储接口，`KeychainHostStore` 兼容旧数据，SQLCipher NativeVaultSession |
| `lib/app/sync_store.dart` / `synced_settings.dart` | GitHub 同步客户端与设置 profile 编解码 |
| `lib/features/system_monitor_panel.dart` / `lib/app/system_metrics.dart` | 监控卡片（CPU/内存/负载/磁盘/SSH 延迟曲线、网卡、Top 进程、Docker 实时占用） |
| `macos/Runner/MainFlutterWindow.swift` | macOS 原生窗口/拖动/TSM 输入源/剪贴板/图像/快速解锁/`removeQuarantine` 通道（`dev.wterm/window`） |
| `macos/Runner/MacQuickUnlock.swift` / `BiometricSigningPolicy.swift` | Secure Enclave + CryptoKit 快速解锁与签名资格预检 |
| `ios/Runner/AppDelegate.swift` | iOS 原生通道（文件夹、剪贴板、字体、生物识别、图像、Scene 多窗口） |
| `android/app/src/main/kotlin/dev/wterm/wterm/MainActivity.kt` | Android 生物识别、APK 安装器、SAF 文件夹、图像解码 |
| `windows/runner/` / `linux/` | Windows/Linux Runner，平台集成与协议注册（Windows `main.cpp` 使用 app_links `SendAppLinkToInstance`） |
| `.github/workflows/build.yml` / `linux.yml` | 统一 Build 工作流 + Linux x64/arm64 可复用/手动工作流 |
| `scripts/` | 构建/打包/发布校验/测试脚本；`macos-signing-fingerprint.txt` 稳定证书 SHA-256 指纹；`android-signing-fingerprint.txt` |
| `test/` | 512 项 Flutter 测试 |
| `docs/` | STATUS、功能审计、路线图、同步/转发/代理/保险库/签名/MCP/外部链接专题文档与 Release Notes |

---

## 4. 已实现的核心能力

### 4.1 SSH、认证与安全
- 密码、加密私钥、SSH 证书、keyboard-interactive/MFA、持久交互式身份；多级跳板路由（最多 4 跳）逐跳指纹/MFA/取消/整链清理。
- 未知主机指纹必须界面确认，已保存指纹变化阻断；命名 HTTP CONNECT / SOCKS5 代理（继承/指定/直连，不 fallback）。
- 本地 `-L`、远程 `-R`、动态 SOCKS5 `-D` 转发与规则管理。
- 导入 CSV/TSV、PuTTY、SecureCRT、MobaXterm、Xshell、Excel 主机。
- SQLCipher 保险库、Touch ID/Face ID/Windows Hello/Android 生物识别、`MacQuickUnlock` Secure Enclave v2（`biometric-unlock-v2.json`，取消/失败可用主密码；升级后需重新启用，旧 Keychain 项不自动读取）、Android 切换隐私遮罩。
- macOS 代码签名资格检查拒绝未签名/adhoc；自签名可用；Touch ID 密钥不依赖 Keychain access group。

### 4.2 终端与工作区
- 多标签/拖拽分屏/嵌套分屏/双窗格/四宫格、窗格拖动重排、分隔线拖拽/双击均分、标签拖拽排序/重命名。
- 会话与视图分离；断线原位重连（断线终端焦点按 Enter/小键盘 Enter 重连）；布局恢复（不恢复网络会话）；多窗口/独立终端窗口与收回。
- 输入广播（当前标签/全部连接）；终端搜索、关键字高亮、链接/路径下划线、Cmd/Ctrl+点击打开；右键菜单、选择即复制开关、固定命令、命令历史/补全、底部撰写栏、会话/机器信息栏。
- 终端内 AI/MCP 执行记录浮层（1.1.62）：显示 AI 与 MCP 命令及状态/输出预览，不向交互 shell 注入字符；后台面板与 MCP 后台终端弹窗预览同步显示。
- 右侧统一侧栏：文件、监控、AI、后台、tmux；宽屏可拖拽调宽；右边缘悬浮拉手彻底隐藏/恢复；右上角普通后台终端快捷按钮已删除。
- tmux 管理（会话列表/新建/重命名/结束，侧栏嵌入；解析真实制表符）。
- 系统监控卡片：首屏不转圈，并行获取 CPU/内存/负载/磁盘/延迟、网卡对齐表、Top 进程（过滤 `ps` 自身）、Docker 占用，5 秒刷新，曲线纵轴/悬停百分比提示；可复制 PID、结束进程；底部无说明性注释。

### 4.3 文件与传输
- SFTP 浏览、路径编辑、上传/下载、重命名、删除、权限；目录跟随终端 OSC 7 与被动提示符解析（`user@host:/path`、`~/path` 等），**不向终端发送探测命令**。
- 上传/下载队列、字节进度/百分比、取消、失败项重试、跨标签下载队列；拖拽上传/覆盖策略、单文件上限、目录递归。
- 文件夹上传（iOS 安全作用域、Android SAF 缓存复制与取消、桌面选择器/拖拽）；移动端批量下载含目录打包 ZIP 并可取消；临时分享文件 15 分钟延迟清理与启动清扫。
- 文本编辑/预览：文本、Markdown、图片、PDF、OOXML；SVG 内嵌（10 MB 上限）；macOS/iOS/Android AVIF/HEIC/HEIF 系统解码回退（Windows/Linux 回退系统应用/分享）；ZMODEM `rz`/`sz`（真实 lrzsz 双向互操作）。

### 4.4 AI 助手
- OpenAI 兼容多服务商预设：OpenAI、DeepSeek、通义千问、Moonshot/Kimi、智谱、Gemini（兼容端点）、SiliconFlow、OpenRouter、Ollama、自定义；设置跨平台共享同步（`settings/ai` profile）。
- 读取全部/最近行数终端上下文，发送前脱敏凭据/私钥/Token；AI 回答 Markdown 渲染（`flutter_markdown_plus`）；Enter 发送/Shift+Enter 换行/IME 组合保护。
- 自动只读诊断工具（`run_command` 白名单）与“在当前终端执行/后台终端执行”；高危命令在 AI 面板中仍强制审批；执行结果不再插入聊天气泡，只进入后台记录并显示在终端浮层。
- 对话历史存入 SQLCipher `conversations`（最多 100 会话/500 消息；2 MiB 同步上限；8 分片 `ai-history-0..7` 同步；JSON 导出/导入）；历史列表/新建/删除/加载。
- DeepSeek 等 `reasoning_content` 捕获、历史回传；流式/重试/取消与超时；`onToolResult` 可脱敏。

### 4.5 MCP 服务（本地）
- **端点**：Streamable HTTP `http://127.0.0.1:18765/mcp`（默认端口被占自动顺延）；兼容 SSE `http://127.0.0.1:18765/sse` + `/messages?sessionId=...`；仅回环监听；保险库锁定/应用退出/Workspace 销毁自动停止。
- **认证**：`Authorization: Bearer <token>` / `X-WTerm-MCP-Token` / `?token=`；令牌存安全存储 `wterm.mcp.token.v1`（读取失败使用会话临时令牌）。设置 → 常规 → MCP 服务可查看地址/令牌、复制、切换确认模式、打开后台终端。
- **方法**：`initialize`（capabilities tools/resources/prompts）、`tools/list`、`tools/call`、`resources/list/templates/read`、`prompts/list/get`、`ping`。
- **工具（46 个）**：
  - 工作区/终端：`app_status`、`list_windows`、`get_active_context`、`list_tabs`、`list_hosts`、`get_host`、`list_identities`、`list_folders`、`list_sessions`、`open_terminal`、`read_terminal`、`send_terminal`、`run_command`、`list_background_terminals`、`bring_terminal_to_front`、`close_terminal`。
  - 文件：`list_files`、`read_file`、`write_file`（≤256 KiB + 乐观冲突检查）、`make_directory`、`rename_path`、`delete_path`。
  - 片段：`list_snippets`、`save_snippet`、`delete_snippet`。
  - 监控/容器：`list_processes`、`kill_process`（信号白名单）、`list_docker_containers`、`docker_action`（start/stop/restart/pause/unpause）、`get_metrics`。
  - tmux：`list_tmux_sessions`、`capture_tmux_pane`、`create_tmux_session`、`rename_tmux_session`、`kill_tmux_session`。
  - 转发：`list_forwardings`、`start_forward`、`stop_forward`。
  - 主机/同步：`save_host`（仅元数据，保留未传 `environment`/`icon`）、`delete_host`、`sync_status`、`run_sync`、`list_sync_history`、`list_sync_conflicts`、`resolve_sync_conflict`、`restore_sync_revision`。
- **资源**：`wterm://windows`、`wterm://windows/main/active-terminal?tail=&scope=&redact=`、`wterm://sessions`、`wterm://sessions/{id}/terminal`、`wterm://hosts`、`wterm://background-terminals`。
- **提示词**：`diagnose_current_terminal`、`inspect_background_ai_terminal`、`inspect_host_health`。
- **危险操作确认（调用方 AI 确认）**：默认 `McpServer.requireConfirmation=true`。工具侧不弹任何 W Term 确认框；首次调用危险工具返回正常结果（`isError` 非 true）：
  - `structuredContent: { requiresConfirmation: true, tool, client, confirmationToken, summary, expiresInSeconds: 120 }`；
  - `content[0].text` 给出摘要与重试说明；
  - 调用方 AI 向用户确认后，使用相同工具/相同参数额外传 `confirmation_token` 重试；
  - 令牌随机 18 字节 Base64Url、单次使用、绑定工具名与规范化参数 JSON、120 秒过期；参数变化/重复/过期返回新令牌；
  - 始终确认：`close_terminal`、`write_file`、`make_directory`、`rename_path`、`delete_path`、`save_snippet`、`delete_snippet`、`kill_process`、`docker_action`、`rename_tmux_session`、`kill_tmux_session`、`start_forward`、`stop_forward`、`save_host`、`delete_host`、`run_sync`、`resolve_sync_conflict`、`restore_sync_revision`；`send_terminal`（`enter != false`）/`run_command` 命中 `isHighRiskCommand` 时确认；工具 schema 自动注入 `confirmation_token`。
  - **无需审批模式**：MCP 服务弹窗开关持久化 `wterm.mcp.approval.v1`（`required` / `none`）；关闭后危险工具直接执行；`app_status.requiresConfirmation` 反映当前模式；切换时清空待确认令牌。
  - 主机指纹确认、交互式认证挑战仍必须在 W Term 原生界面完成，不能被该开关绕过。
- **后台 MCP AI 终端**：`open_terminal` 默认创建后台真实 SSH 交互会话（需要目标主机保存身份；未知指纹/认证仍走原生确认）；不占标签页；`_Session` 记录 `background/mcpClient/mcpTitle`；顶部 `top-mcp-background-button`（机器人图标 + 数量徽标）打开 `McpBackgroundDialog` 实时列表；`bring_terminal_to_front`/“打开到前台”复用同一 `_Session`/连接/缓冲，原会话 ID 不变并退出聚焦模式；MCP 侧继续可用；MCP 客户端断开不关闭后台会话。
- **命令记录**：`mcpRunCommand`、`mcpKillProcess`、`mcpDockerAction`、`mcpListProcesses`、`mcpListDockerContainers`、`mcpGetMetrics`、`_mcpRunRemote`（tmux 列表/捕获/创建/重命名/结束）全部经 `backgroundTerminal.run(..., source:'MCP')` 执行记录；`mcpListBackgroundTerminals` 预览仍读取终端缓冲；`_mcpBackgroundPreview` 合并最近 2 条 AI/MCP 命令 + 终端尾部；右侧后台面板与终端浮层可查看。
- **安全**：不返回主密码、私钥、API Key、代理密码、恢复码、同步令牌；`read_terminal` 默认 `redact`；`write_file` ≤256 KiB；Docker 动作/容器名、tmux 名称/目标、kill 信号白名单校验；不提供未授权主机连接或自动改指纹。

### 4.6 外部 SSH 链接（1.1.61）
- 格式：`ssh://user:pass@host:port?name=...&token=...`；Xshell `xshell://ssh://...` / `xshell://open?url=` / `?target=` / `?c=` / `?command=` / host 查询参数；iTerm2 `iterm2:/command?c=ssh ...`（仅允许 ssh 及 `-p`/`-l`/`-4`/`-6`/`-v`/`-q`，拒绝元字符/未知选项）与 `iterm2://ssh://...`。
- 解析校验：拒绝 `%` 编码/空白/控制字符主机、非法端口（含原始显式 `:0`）、脚本拼接；支持 IPv6 方括号与嵌套 scheme 规范化；异常链接返回 null 不抛异常。
- 流程：匹配已保存主机（host+port+username 唯一且有保存身份、链接无密钥）→ 直接使用已保存身份；否则弹 `external-ssh-dialog`（用户名/一次性密码或 Token 可改），连接走临时 `_ConnectIntent`，不写主机库、不保存凭据，连接结束/取消即清空内存；无密钥且用户名匹配已保存主机可用已保存身份。
- 桌面注册：macOS `Info.plist` URL Schemes `wterm/ssh/xshell/iterm2`；Windows `installer/wterm.iss` 写 HKCU URL Protocol + `windows/runner/main.cpp` 调 `SendAppLinkToInstance()` 转发并唤起窗口；Linux `linux/dev.wterm.wterm.desktop` 打包到 `wterm.desktop`，说明 `xdg-mime default` 注册，命令行参数同样识别。iOS/Android 未注册外部终端协议。
- 初始 `pendingDeepLink` 冷启动消费：Workspace `initState` 若已有 pending 会 postFrame 触发 `_deepLinkReceived`。

### 4.7 GitHub 加密同步
- 仅 GitHub 私有仓库，单 AES-GCM 加密快照 `wterm-packet.json`；按记录 3-way 合并/tombstone；未变化跳过发布；冲突审阅、历史版本恢复（新提交）、密钥轮换/恢复码、自动同步、同步范围。
- 应用设置按平台 profile（macos/windows/ios/android/linux）存储；共享 `ai` profile 存 AI 配置；`ai-history-0..7` 存 AI 对话历史，控制体积并兼容旧 Rust 校验信封。
- 左下角同步按钮显示状态，点击打开锚定按钮的 `SyncStatusPopover`（立即同步/恢复/冲突/历史/设置/取消）；完整配置在 设置 → 同步 → GitHub 同步设置；自动/手动共用 `_syncTask` 单飞后台任务，关闭浮窗/设置仍继续并在完成提示。
- 同步失败待处理/恢复文件/状态刷新逻辑见 `docs/SYNC*.md` 与 `lib/app/sync_store.dart`、`lib/app/vault_store.dart`。

### 4.8 更新与 macOS 签名/钥匙串（重要）
- 检查更新：GitHub API `releases/latest`；403/429/网络错误自动回退 `releases.atom` 解析版本/说明与 `releases/expanded_assets/<tag>` 解析附件；触发 403/429 后本次运行 API 暂停 30 分钟；macOS 按 `Abi.current()` 选择 arm64 x64/Intel DMG，Linux 按架构选 tar.gz，Android 选 APK，Windows 选 setup EXE；SHA256SUMS 校验失败不打开安装包。
- Linux：`xdg-open` 打开下载目录；Android：`dev.wterm/updater installApk` 走系统安装器；Windows：分离 PowerShell helper 等待 2 秒后 `/VERYSILENT /SUPPRESSMSGBOXES /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS` 安装并退出应用；macOS：先 `clearMacUpdateQuarantine`（原生 `dev.wterm/window.removeQuarantine` → `removexattr("com.apple.quarantine")`，失败回退 `/usr/bin/xattr -d`），再 `/usr/bin/open` DMG 并检查退出码。
- **macOS 更新无法打开根因（1.1.62）**：下载 DMG（包括应用内下载）带 `com.apple.quarantine`（来源 W Term/Edge），复制 App 后继承隔离属性；CI 历史每次标签用 `openssl req` 生成新的 2 天临时自签证书，Gatekeeper 报 `unknown certificate chain` / `Prompt shown`，且每次更新改变证书与钥匙串 ACL。1.1.62 起移除隔离属性并支持稳定签名 Secret；本机 1.1.62/1.1.63 DMG 用本机受信任 `W Term Vault Code Signing` 证书本地签名（leaf `df8e0619fa950313da156675f69c72e0f54f76a9`，证书 SHA-256 `47:D1:8B:00:81:17:BF:2A:CB:77:A7:7C:22:92:85:3A:94:25:A8:A9:46:EC:E8:34:BC:0E:72:11:38:07:11:6C`）。
- **CI 稳定签名 Secret（当前未配置）**：`MACOS_SIGNING_CERT_P12`（Base64 P12）、`MACOS_SIGNING_CERT_PASSWORD`；`build.yml` Apple release 导入后校验证书 SHA-256 等于 `scripts/macos-signing-fingerprint.txt`，否则 tag 构建失败；未配置 Secret 时回退临时自签。当前 GitHub 仅配置 Android 4 个 Secrets，macOS Secrets 尚未配置；后续自动化标签发布应配置以保持稳定签名。导出方式：Keychain Access 导出 `W Term Vault Code Signing` 为 p12，`base64 < file | gh secret set MACOS_SIGNING_CERT_P12`，`gh secret set MACOS_SIGNING_CERT_PASSWORD`。**不要把 p12/密码提交进仓库**。
- **macOS 钥匙串单容器（1.1.63）**：`WTermSecureStorage` 在 macOS 将生产模块（auto_backup、trust_store、command_history、recent_hosts、mcp_server、ai_assistant、host_store）统一读写单个 `wterm.secure-container.v1` 项，服务名 `W Term 安全存储`，JSON `{v:1, items:{key:value-or-null}}`；首次读旧键时惰性迁移旧 `flutter_secure_storage_service` 项并缓存，旧项保留但之后不再访问；进程内串行队列；`FlutterSecureStoragePlatform.instance` 变化自动重置缓存（兼容测试 mock）。旧版约有 7 个 W Term 旧项（`wterm.auto-backup.key.v1`、`wterm.command-history.key.v2`、`wterm.known-hosts.v1`、`wterm.ai-profiles.v1`、`wterm.mcp.token.v1`、`wterm.mcp.approval.v1`、`wterm.recent-hosts.v1`）；升级到 1.1.63 首次使用会按实际使用的旧项各弹一次授权，迁移后后续启动/更新只读单容器（同一稳定证书零弹窗；签名变化最多一次）。**其他平台直接委托原 FlutterSecureStorage，不变**。
- 注意：macOS 自签证书/更新仍需首次用户信任或允许；其他 Mac 未信任证书时 Gatekeeper 可能提示；应用内更新移除隔离可避免此问题。

---

## 5. 最近重要修复与设计细节

- **AI/MCP 命令可见性（1.1.62）**：终端 `TerminalPane` 右上角 `TerminalCommandOverlay` 按会话 `connectionId` 显示来源为 `AI`/`MCP` 的命令记录，可折叠/隐藏/展开最近 8 条、显示状态/输出预览/打开后台面板；不向交互式 shell 写字符（避免破坏提示符/full-screen 程序）。MCP 的显式/监控/tmux 命令均记录到 `BackgroundTerminal`（最多 100 条/连接，仅内存），AI 自动工具与“后台终端执行”统一 `source:'AI'`；右侧后台面板保留完整输出；MCP 后台终端弹窗预览显示最近 2 条命令 + 终端尾部。
- **右上角入口精简（1.1.62）**：用户要求删除右上角普通后台终端按钮，已移除 `top-background-terminal-button`（terminal 图标 `panel.toggle(background)`）；保留 `top-mcp-background-button`（机器人图标，打开 MCP 后台终端列表/接管）以及右侧栏“后台”标签、AI 菜单“打开后台终端”、终端浮层打开后台面板。若用户进一步要求删除 MCP 按钮，再处理；不要擅自改变其余入口。
- **MCP 调用方确认（1.1.61）**：详见第 4.5 与 `docs/MCP.md`；`mcp_server.dart` 中 `_PendingConfirmation`/`_confirmationLifetime`/`_alwaysConfirmTools`/`_needsConfirmation`/`_consumeConfirmation`/`_confirmationRequired`；`tools/list` 通过 `_toolDefinitionsForList()` 注入 `confirmation_token`；`initialize.instructions` 说明协议；确认令牌写入安全存储模式。无审批模式 `wterm.mcp.approval.v1`。Workspace 中 `mcpConfirm` 已删除，不要恢复工具侧确认 UI。
- **外部链接解析（1.1.61）**：`deep_links.dart` 含 `ExternalSshRequest`、`parseExternalSshUri`/`parseExternalSshLink`、`_parseSshUri`/`_parseSshCommand`/`_parseExternalUri`、`_hasExplicitZeroSshPort`、`deepLinkFromArguments`；Workspace `_openExternalSsh`/`_pendingExternalSsh`/`_externalSshDialogOpen` 与 `connect()` 外部临时分支。注意 Dart `Uri.parse` 会把 `xshell://ssh://host` 规范化为 `xshell://ssh//host`，已有专门处理；显式 `ssh://host:0` 需用 `parseExternalSshLink(String)` 在原始文本上拒绝（测试覆盖）。
- **macOS `removeQuarantine` 原生通道**：`MainFlutterWindow.swift` 的 `windowChannel` `switch call.method` 新增 `"removeQuarantine"`，参数为路径字符串，使用 `removexattr`，成功或 `errno == ENOATTR` 返回 true；Dart `clearMacUpdateQuarantine` fallback `xattr -d`。已在 1.1.62/1.1.63 的 macOS 预览构建中编译通过。
- **无自动终端探测**：Directory 跟随只用 OSC 7 与被动提示符解析；不要在终端写命令/提示；AI/MCP 命令显示用浮层而非向 shell 注入。

---

## 6. 构建、测试与工具链

```bash
# 本机工具链（项目自带 .toolchains）
source scripts/env.sh            # CARGO_HOME/RUSTUP_HOME/PUB_CACHE/PATH，并设置 NO_PROXY
flutter pub get --enforce-lockfile
flutter analyze
flutter test                     # 全量 512 项（macOS 测试环境执行）
flutter test test/secure_store_test.dart   # 新包装器定向测试
```

- Flutter SDK 本机路径示例 `/Users/a5580/development/flutter/bin`；项目 `.toolchains` 也有 Flutter/Rust。
- Rust 核心校验（当前一轮若改 Rust 必须全部执行并提交生成绑定）：

```bash
cargo fmt --manifest-path rust/Cargo.toml -- --check
cargo clippy --manifest-path rust/Cargo.toml --locked --all-targets -- -D warnings
bash scripts/test-core.sh
bash scripts/test-vault-bridge.sh
# 需要时：flutter_rust_bridge_codegen generate
```

- 本地 macOS 签名构建（会生成/修改本地 CocoaPods/Xcode 生成文件，**不要提交**）：

```bash
# 前提：login keychain 中存在 "W Term Vault Code Signing" 私钥身份
bash scripts/build-macos-signed.sh                         # arm64 → build/macos-signed/...
WTERM_MACOS_ARCH=x86_64 bash scripts/build-macos-signed.sh # Intel → build/macos-signed-x86_64/...
bash scripts/package-macos-dmg.sh                          # build/macos/wterm-macos-<ver>-<build>-arm64.dmg
WTERM_MACOS_ARCH=x86_64 bash scripts/package-macos-dmg.sh  # ...-intel.dmg
```

- **本地构建 Pods 坑**：若 `xcodebuild` 报 `/Target Support Files/Pods-Runner/Pods-Runner-frameworks-Release-input-files.xcfilelist` 找不到，先在 `macos/Flutter/Flutter-Release.xcconfig` / `Flutter-Debug.xcconfig` 顶部临时加 `#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner-<config>.xcconfig"`（或完成本地 pod 集成），构建/打包后再 `git checkout --` 还原这些生成文件。`scripts/build-macos-signed.sh` 生成后要核对 `codesign --verify --deep --strict`、`Authority=W Term Vault Code Signing` 与 designated requirement leaf `df8e0619...`。
- 本地 Apple 调试构建/模拟器构建会改 `ios/Podfile*`、`macos/Podfile*`、xcconfig、pbxproj、workspace 文件与 `analysis_options.yaml`；提交前 revert 生成改动（`git status` 只保留业务源码/文档）。
- 测试工具：`test/secure_store_test.dart` 验证迁移单容器/墓碑；`test/mcp_server_test.dart`（5 项）覆盖工具/prompts/确认令牌单次使用与参数绑定/无需审批/HTTP 认证/后台终端弹窗；`test/deep_links_test.dart`（7 项）覆盖外部链接；`test/background_terminal_test.dart`（4 项）覆盖 AI/MCP 命令记录浮层；其余 490 项见 `test/`。
- Rust CI 基线：**132 passed / 20 ignored**（本轮新增编辑安全保存与文件夹原子追加用例；CI 继续执行 fmt/clippy/test-core/vault bridge）。

---

## 7. 发布流程（当前实际做法）

### 7.1 正常/回退门禁

1. 修改版本三处：`pubspec.yaml`、`lib/app/update_checker.dart`、README/STATUS 及审计/路线图/Release Notes。
2. 本地完成 `flutter analyze`、`flutter test`，必要时本地 macOS 编译；运行 Rust 校验（若改 Rust）。
3. `git push origin main`，等待主分支 CI（`validate` + `windows` + `android` + `linux x64/arm64`）全绿。GitHub 托管 macOS runner 容量不足时会取消/排队 `validate`，需要 `gh run rerun <run> --failed` 或等待重跑；不要在 main CI 红时打标签。
4. `git tag -a v<version> <sha> -m "W Term <version>" && git push origin v<version>`。标签工作流执行 `validate`、`windows`、`android`、`linux`（x64+arm64）、`apple-release`、`publish`。
5. 等待标签构建任务（`validate/windows/android/linux/apple-release`）全部成功。若 `publish` 因 macOS runner 容量长期排队/被取消，**取消排队的自动 publish，使用本次 run artifacts 手动发布**（1.1.61/1.62/1.63 均采用此回退）：
   - 下载 `wterm-apple-release`、`wterm-windows-release`、`wterm-android-release`、`wterm-linux-x64`、`wterm-linux-arm64` artifacts（`gh run download <run> -n <name> -D <stage>/...`）；
   - macOS 使用本地稳定签名 DMG（`build/macos/wterm-macos-<version>-<build>-arm64.dmg` 与 `-intel.dmg`，避免 CI 临时证书）；iOS IPA 用 CI `wterm-apple-release` 内未签名 IPA；Windows 取 installer EXE 并 zip `x64/runner/Release` 生成 portable ZIP；Android 取 `app-release.apk` 改名 `wterm-android-<version>-<build>.apk`；Linux 拷贝两个 tar.gz；
   - 在 release 临时目录运行 `bash scripts/verify-release-artifacts.sh <version> <build> <release_dir>`（生成 `SHA256SUMS.txt`）；
   - `gh release create v<version> --draft --title "W Term <version>" --notes-file docs/RELEASE_NOTES_<version>.md`（若已存在 draft 则上传）→ `gh release upload v<version> <release_dir>/* --clobber` → `gh release edit v<version> --draft=false --latest`；
   - 重新下载 Release 全部 9 个附件，`shasum -a 256 -c SHA256SUMS.txt`，核对 IPA `CFBundleShortVersionString`/`CFBundleVersion`、APK `classes.dex` + 三 ABI `libapp.so`/`libwterm_core.so` + 版本字符串、Linux `wterm.desktop` 与版本、macOS `codesign --verify --deep --strict` + designated leaf；
   - 将验证结果写入 `docs/STATUS.md`、`docs/DELIVERY_HANDOVER.md`、`docs/RELEASE_NOTES_<version>.md`，`gh release edit <tag> --notes-file ...` 同步正文，提交 `Record v<version> release verification` 并推 main，等待最终 docs 提交 main CI 绿。
6. 发布后复核内容：9 个附件齐全；APK release 签名指纹保持
   `22:AF:14:BD:CC:5E:CA:E7:27:6E:63:2A:65:41:8A:45:CF:0B:7E:62:B8:8B:55:87:8B:69:38:5F:59:99:AC:C7`
   （`scripts/android-signing-fingerprint.txt`）；macOS 稳定证书 leaf `df8e0619fa950313da156675f69c72e0f54f76a9`（SHA-256 `47:D1:8B...`）。

### 7.2 签名/Secrets 现状

- **Android**：GitHub Secrets 已配置 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`；CI 用 `apksigner` 校验；长期 release keystore 在仓库外，绝不可轮换/丢失。
- **macOS**：当前 GitHub Secrets **未配置** `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD`，自动化标签构建会走临时自签回退（仅 2 天有效期、每次指纹不同）。1.1.62/1.63 的 macOS DMG 是本机用受信任的稳定证书签名后手工替换到 Release；后续若希望 CI 自动发布也保持零钥匙串弹窗/稳定 Gatekeeper，需要配置这两个 Secret（导入 P12、密码与 `scripts/macos-signing-fingerprint.txt` 指纹校验流程见 `docs/MACOS_SIGNING.md` 与 `.github/workflows/build.yml` 的 “Prepare macOS signing identity”）。**不要试图导出/提交用户 Keychain 私钥；p12 密码未记录在仓库/文档中。**
- **Windows/Linux/iOS**：Windows 无额外代码签名 Secrets（自签/未签安装包，现有流程）；iOS 输出未签名 IPA；Linux 无签名。

---

## 8. 已知限制、环境风险与待真机验收

### 已知限制/边界
- macOS 自签名（无 Apple Developer ID / 公证）：其他未信任该证书的 Mac 首次打开仍可能被 Gatekeeper 提示；应用内更新移除隔离属性，推荐应用内更新。稳定证书 Secret 未配置时 CI 自动构建仍是临时证书（App 仍可因更新移除隔离属性而启动，但钥匙串/信任连续性弱化；需配置 Secret）。
- macOS 钥匙串单容器：升级到 1.1.63 的**首次**启动仍会为实际使用的旧 `flutter_secure_storage_service` 项逐个弹授权（迁移需要），之后单容器；用户应点击“允许”或“始终允许”。若拒绝，该旧项下次仍会提示。若后续 CI 证书变化，单容器最多 1 次提示；稳定证书下零提示。
- 右上角普通后台终端快捷按钮已删除；不要让其他提交恢复。
- MCP/AI 命令显示为终端右上角浮层 + 右侧后台面板/弹窗预览，不写入交互式 shell 缓冲，避免破坏提示符/全屏程序；AI 执行 `send_terminal` 直接进 shell 时本身可见。后台记录仅内存、每连接最多 100 条、重启清空。
- MCP `open_terminal` 仅桌面端、仅已保存主机身份、需要解锁保险库；后台会话随锁定/退出关闭；MCP 工具确认可由设置关闭，但主机指纹和交互式认证仍弹 W Term 原生界面。
- 外部链接：Linux 当前非单实例（新进程/窗口）；iOS/Android 未注册外部终端协议；链接凭据只存内存、不自动保存。
- Linux（Ubuntu 24.04）保留系统标题栏/输入法，不支持自动切英文/全局显示快捷键；未做真机全面验收。
- Windows/Linux 无内置 AVIF/HEIC 解码时回退系统应用/分享；Windows 依赖系统扩展。
- 命令历史仅记录主机+用户，不含远端 IP；提示符目录解析仅支持常见提示符，不要注入探测命令。
- 上传/下载队列不跨进程重启恢复；重试只失败项；目录重试保留已有文件补齐缺失。
- 大文件/多标签性能：IndexedStack/隐藏标签已暂停光标/采样/重绘；仍需先测量再改。
- Release publish 依赖 GitHub macOS runner，容量限制会取消/排队；需要按第 7 节回退，不要因为 `publish` 队列而直接标绿。
- 本地工作区不要提交 `docs/DEEPSEEK_OPTIMIZATION_HANDOFF.md`、`docs/reviews/`、`ios/Podfile*`、`macos/Podfile*`；不要 revert 用户业务文档。

### 未执行的真机/现实环境验收
- Apple 真机 Touch ID/Face ID、iPad 多窗口共享解锁/最后窗口关闭锁定、iOS 抽屉手势/签名/真机安装。
- Windows 真机标题栏/拖动/独立窗口/关闭/多显示器 DPI/物理键盘/中文输入法/自动更新安装。
- Android 真机 SAF 目录复制速度/4GB+2000 项上限/取消/缓存清理、ZIP 分享、指纹/面部/虹膜、APK 安装与覆盖升级、隐私遮罩、原生抽屉。
- Ubuntu 24.04 真机桌面交互（输入法、托盘、通知、窗口管理器、独立窗口、更新包替换）。
- 真实 SSH/代理/转发/跳板、真实 GitHub 双设备同时同步与冲突、弱网/后台/外接键盘、至少四周日用。
- 真实外部 AI 客户端（MCP 确认令牌/无需审批模式/后台终端接管）、真实浏览器/堡垒机唤起 ssh/xshell/iterm2 协议及 Windows/macOS/Linux 单实例行为。
- macOS 稳定证书 Secret 配置后标签构建、真实 Gatekeeper/钥匙串迁移（1.1.63 从旧版升级）及多版本连续更新实测。

---

## 9. 推荐下一步

1. **最高优先级：补齐 macOS 签名 Secret**（若用户能提供现有 `W Term Vault Code Signing` P12 密码/授权 Keychain 导出）：配置 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD`，跑一次 `workflow_dispatch`/标签验证 “Prepare macOS signing identity” 并确认稳定证书 leaf 一致；否则保持本机稳定签名 + 回退发布，并确保每次版本说明标注。
2. 在真实 Mac 上验证 1.1.63 钥匙串迁移：从旧版升级首次授权数量、迁移后再次启动/后续更新是否不再弹窗；若旧项提示仍多，可考虑在 `WTermSecureStorage` 对非关键旧键（如 `recent-hosts`/`mcp.approval`）直接墓碑而不读旧项，或提供设置页一次性授权迁移入口（先征求用户意见，不丢同步/AI/主机指纹/历史/备份密钥）。
3. 真机/真实环境验收按 `docs/DEVICE_ACCEPTANCE.md` 记录结果；发现真实故障优先根因修复。
4. 性能/体验可选优化：被动目录解析更多提示符、IndexedStack/多分屏构建测量优化、更新器自动化（配置 Secret 后移除手工回退）；不要添加被延期的云/团队/Gist/S3/Web 模块。
5. 任何修改完成后：更新对应测试、跑 `flutter analyze` + `flutter test`，按第 7 节发布/记录证据，并保持 README/STATUS/审计/路线图/Release Notes 同步。

---

## 10. 交接检查清单

- [ ] 已读 `docs/STATUS.md` 顶部（1.1.67/1.1.66/1.1.65……）与 `docs/CLOUDTERM_FEATURE_AUDIT.md`“仍未完成”。
- [ ] `git status` 仅业务改动；未跟踪的 Podfile、xcconfig、`docs/reviews/`、`docs/DEEPSEEK_OPTIMIZATION_HANDOFF.md` 不被提交。
- [ ] 版本常量三处同步；Release Notes 已创建；README/docs 已同步。
- [ ] `flutter analyze`、`flutter test` 通过（当前 596 项）；Rust 改动时跑 fmt/clippy/test-core/vault bridge/codegen。
- [ ] 主分支 CI 全绿后再打 `v*` 标签。
- [ ] 标签构建或回退流程完成，9 项附件与校验值、签名/版本已复核，STATUS/HANDOVER/Release Notes 证据已更新并推送。
- [ ] 未向终端添加自动命令/探针；未恢复普通右上角后台终端按钮；未提交任何密钥/真实数据；未启用被延期的云端范围。
