# W Term 交付与继续开发交接文档

更新日期：2026-12-22
当前产品版本：**1.1.63 (196)**
最新 Release：https://github.com/WuBarlynn/W-term/releases/tag/v1.1.63

本文面向接手继续开发/优化的后续 AI 或开发者。开始工作前，先阅读 [STATUS.md](STATUS.md)、[CLOUDTERM_FEATURE_AUDIT.md](CLOUDTERM_FEATURE_AUDIT.md)、[DEVELOPMENT_ROADMAP_1.1.md](DEVELOPMENT_ROADMAP_1.1.md) 和最新发布说明 `RELEASE_NOTES_1.1.63.md`。

---

## 1. 项目概览

- **定位**：基于 Flutter + Rust 的跨平台 SSH / SFTP 工作区，支持 macOS（Apple Silicon / Intel）、iOS / iPadOS、Windows x64、Android 与 Ubuntu Linux（x64 / arm64）。
- **界面**：Flutter（`lib/`），终端使用 `xterm`，文件/终端/设置/同步/插件界面均在 Flutter 层。
- **核心**：Rust 1.98.1（`rust/`），通过 flutter_rust_bridge 2.13.0 生成绑定（`lib/src/rust/`）处理 SSH 连接、认证、终端流、SFTP、端口转发、本地加密保险库、同步和传输取消。
- **同步范围**：**仅保留 GitHub 私有仓库端到端加密同步**。云端账号、团队/组织共享、Gist/S3、Web 端已被用户明确延期，不要自行扩展。
- **数据安全**：
  - 仓库是公开 MIT 项目，**绝不可提交**真实私钥、token、ssh 密码、签名 keystore、真实业务主机配置。
  - 自动化测试和验证只使用隔离夹具、临时目录、合成凭据；不要连接真实业务 SSH / GitHub / 保险库数据。
  - 不要自动批准未知主机指纹，不要在代理配置失败时回退直连，不要强制推送或删除未知远端同步结果。

---

## 2. 当前交付状态

- 版本常量三处必须同步：
  - `pubspec.yaml`：`version: 1.1.63+196`
  - `lib/app/update_checker.dart`：`appVersion = '1.1.63'`、`appBuild = '196'`
  - `README.md` 与 `docs/STATUS.md` 的当前版本说明
- 当前发布验证：
  - 1.1.61 主分支 CI [50952715658](https://github.com/WuBarlynn/W-term/actions/runs/50952715658) 全绿；标签工作流 [50956570975](https://github.com/WuBarlynn/W-term/actions/runs/50956570975) 的 validate/windows/android/linux/apple-release 全部成功，publish 因 macOS runner 容量取消后按回退流程本地校验并发布，9 项附件重新下载复核通过（详见 `docs/STATUS.md` 1.1.60 / 1.1.61 记录）。
  - 1.1.62 主分支 CI [50986530784](https://github.com/WuBarlynn/W-term/actions/runs/50986530784) 全绿；标签工作流 [50990929899](https://github.com/WuBarlynn/W-term/actions/runs/50990929899) 的 validate/windows/android/linux/apple-release 全部成功，publish 排队期间取消自动发布，使用 CI 非 macOS 产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS DMG 本地组装校验后发布，9 项附件重新下载复核通过（macOS leaf `df8e0619...` / 证书 SHA-256 `47:D1:8B...`）。后续自动化标签发布需配置 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD` Secret 保持同一稳定签名，配置方法见 `docs/MACOS_SIGNING.md`。
  - 1.1.63 主分支 CI [51000885591](https://github.com/WuBarlynn/W-term/actions/runs/51000885591) 全绿；标签工作流 [51004746111](https://github.com/WuBarlynn/W-term/actions/runs/51004746111) 构建任务全部成功，publish 排队取消后用 CI 非 macOS 产物与本地稳定签名 macOS DMG 组装校验发布；9 项附件重新下载校验通过（IPA 1.1.63 (196)、APK ABI/签名、Linux、macOS leaf `df8e0619...`）。
  - Release 共 9 个条目（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE/Portable ZIP、Android APK、Linux x64/arm64 tar.gz、SHA256SUMS.txt）；1.1.62 下载后 SHA-256、`verify-release-artifacts.sh`、IPA/APK 版本、APK 签名与 macOS 稳定证书签名均已复核。
  - Flutter 全量 **500 项测试**通过（新增 macOS 钥匙串单容器迁移测试与 AI/MCP 终端命令记录浮层测试；MCP 确认令牌、无需审批模式、工具/prompts、HTTP 认证、后台终端弹窗、外部 SSH 链接、终端缓冲 tail/visible 等），`flutter analyze` 无问题；Rust 核心本轮未改动，CI 继续运行 **130 passed / 20 ignored**、fmt/clippy 校验。Linux x64 / arm64 由 `.github/workflows/linux.yml` 在 Ubuntu 24.04 与 Ubuntu 24.04 arm64 runner 上构建。
- 历史发布记录、验证命令和每次 Release 的工作流链接集中在 [STATUS.md](STATUS.md)。

---

## 3. 关键目录与文件

| 路径 | 说明 |
| --- | --- |
| `lib/main.dart` | 应用入口、窗口初始化、Rust/设置加载、深链接与托盘 |
| `lib/app/workspace.dart` | 工作区、标签/分屏/文件面板/窗口关闭与桌面交互 |
| `lib/features/terminal_pane.dart` | 终端视图、路径预览、提示符目录解析调度、终端内操作 |
| `lib/features/files_pane.dart` | SFTP 文件面板、上传/下载、预览、移动端分享、目录跟随 |
| `lib/app/terminal_session.dart` | 终端会话、输入跟踪、OSC 7/OSC 9/OSC 133 解析、目录通知 |
| `lib/app/shell_prompt.dart` | 常见提示符目录解析（**不向终端发送命令**） |
| `lib/app/command_completion.dart` | 内置补全、历史建议、远端动态补全查询解析与过滤 |
| `lib/app/native_image.dart` | `dev.wterm/image` 原生解码通道封装 |
| `lib/app/temporary_directory.dart` | 临时目录、分享延迟清理、启动清扫 |
| `lib/app/folder_access.dart` / `folder_upload.dart` | 文件夹访问（iPhone 安全作用域 / Android SAF 缓存导入）与上传计划 |
| `lib/app/share_archive.dart` | 移动端文件夹 ZIP 打包 |
| `lib/features/detached_terminal.dart` | 独立终端窗口（Windows 标题栏/拖动/控制） |
| `lib/features/sync_status_popover.dart` | 主页同步状态浮动弹窗（状态、立即同步/恢复/冲突/历史、取消与设置入口） |
| `lib/features/right_sidebar.dart` | 右侧统一侧边栏、面板状态与右边缘悬浮拉手 |
| `lib/features/system_monitor_panel.dart` | 侧栏监控卡片（CPU/内存/延迟/Top 进程/Docker 实时状态） |
| `lib/features/background_terminal_panel.dart` / `lib/app/background_terminal.dart` | 后台终端日志面板与独立 SSH 后台执行通道 |
| `lib/app/ai_history.dart` | AI 历史对话模型、SQLCipher 存储接口、8 分片同步编解码与 JSON 导出导入 |
| `lib/app/mcp_server.dart` | 本地 MCP Server（Streamable HTTP/SSE、46 个工具/资源/prompts、令牌认证、调用方确认令牌与无需审批模式） |
| `lib/features/mcp_background_dialog.dart` | 后台 MCP 终端列表与前台接管弹窗 |
| `lib/features/terminal_command_overlay.dart` | 终端内 AI/MCP 执行记录浮层（命令、来源、状态、输出预览） |
| `lib/app/secure_store.dart` | macOS 单钥匙串容器包装器与旧键惰性迁移（其他平台委托原实现） |
| `lib/app/deep_links.dart` | `wterm://connect` 与 `ssh://` / Xshell / iTerm2 外部链接解析、一次性凭据模型 |
| `docs/EXTERNAL_SSH_LINKS.md` / `docs/MCP.md` | 外部 SSH 协议与 MCP 端点/确认协议专题文档 |
| `lib/features/sync_dialog.dart` | 设置内的 GitHub 同步配置/恢复码/轮换/冲突/历史界面 |
| `rust/src/api/client.rs` | SSH/SFTP/传输/取消/状态采样等核心 API |
| `rust/src/session.rs` | 会话、认证与连接生命周期 |
| `android/app/src/main/kotlin/dev/wterm/wterm/MainActivity.kt` | Android 生物识别、APK 安装、SAF 文件夹导入取消、图像解码 |
| `ios/Runner/AppDelegate.swift` | iOS 原生通道（文件夹、剪贴板、字体、生物识别、图像解码、Scene 多窗口） |
| `macos/Runner/MainFlutterWindow.swift` | macOS 原生窗口、拖动、剪贴板、字体、生物识别、图像解码 |
| `windows/runner/` | Windows Runner；隐藏标题栏由 Dart 的 `window_manager` 设置 |
| `linux/` | Ubuntu Flutter GTK Runner（`my_application.cc` 标题、版本通道、多窗口回调）与 CMake 工程 |
| `.github/workflows/build.yml` | 统一 Build 工作流（分支验证 + 标签发布，含调用 Linux 工作流） |
| `.github/workflows/linux.yml` | Linux 专用可复用/手动工作流（Ubuntu x64 / arm64 构建、打包、可选附加到已有 Release） |
| `scripts/package-linux.sh` | 打包 Linux tar.gz（ELF 架构、版本字符串与 bundle 结构检查） |
| `scripts/verify-release-artifacts.sh` | 发布附件结构与 SHA256 校验（存在 Linux 包时一并校验 7/9 项） |
| `test/` | 500 项 Flutter 测试 |
| `docs/` | STATUS、功能审计、路线图、发布说明与专题文档 |

---

## 4. 工具链与常用命令

```bash
# Flutter SDK 在本机的路径示例；如未在 PATH 中请替换为实际路径
export PATH="/Users/a5580/development/flutter/bin:$PATH"

flutter pub get --enforce-lockfile
flutter analyze
flutter test

# Rust 核心校验（CI 中执行）
cargo fmt --manifest-path rust/Cargo.toml -- --check
cargo clippy --manifest-path rust/Cargo.toml --locked --all-targets -- -D warnings
bash scripts/test-core.sh

# Apple 本地构建（会生成本地 Podfile / 修改 xcodeproj；不要提交这些生成改动）
flutter build macos --debug
flutter build ios --debug --simulator --no-codesign
```

- 修改 `rust/src/api/` 后运行 `flutter_rust_bridge_codegen generate`，并把 Rust 与生成绑定一起提交。
- **工作区注意**：本地 Flutter 构建/测试会生成或修改未跟踪的 `ios/Podfile`、`ios/Podfile.lock`、`macos/Podfile`、`macos/Podfile.lock`，并可能修改 `ios/Flutter/*.xcconfig`、`macos/Flutter/*.xcconfig`、`ios/Runner.xcodeproj/project.pbxproj`、`macos/Runner.xcodeproj/project.pbxproj` 和 workspace 配置。这些属于本机 CocoaPods 集成产物，**提交前 revert 生成改动，不要提交 Podfile/xcconfig/pbxproj**。

---

## 5. 发布流程与签名

### 5.1 单一 Build 工作流

- 分支推送：`validate`（Flutter analyze/test、Rust fmt/clippy/test、Python 测试、vault bridge、macOS/iOS 模拟器构建）、`windows`、`android` 执行；`apple-release` 与 `publish` 因 `if: startsWith(github.ref, 'refs/tags/v')` 显示 skipped，这是正常设计。
- 标签推送：`validate`、`windows`、`android`、`linux`（调用 `linux.yml`，x64 + arm64）、`apple-release` 执行，生成 DMG（arm64/Intel）、未签名 IPA、Windows 安装包/便携 ZIP、Android APK、Linux x64/arm64 tar.gz，`publish` 校验后创建并公开 Release。
- Linux 专用工作流 `.github/workflows/linux.yml`：`workflow_dispatch` 可填写 `release_tag`（如 `v1.1.53`）只构建 Linux 并通过 `gh release download/upload` 把 Linux 包与更新后的 `SHA256SUMS.txt` 追加到已有 Release（不重建/覆盖原平台附件）；`workflow_call` 供 `build.yml` 复用。arm64 因上游未发布 Linux arm64 Flutter SDK 压缩包，首次从 Flutter `3.47.4` 源码引导（缓存 `~/flutter`）；运行时依赖见 Linux 包内 `README-linux.txt`。
- 发布前必须先让 main 分支构建全绿，再打 `v<version>` 标签（用户明确要求）。
- 版本号、构建号、`pubspec.yaml`、`update_checker.dart`、README、STATUS、审计、路线图、Release Notes 必须在同一次提交/标签内同步。

### 5.2 发布产物与校验

- `scripts/verify-release-artifacts.sh 1.1.x <build> <release-dir>` 校验六个二进制名称、非空、macOS DMG 版本/架构、IPA Payload、Windows `wterm.exe`、APK `classes.dex` 和 `lib/*/libwterm_core.so`；若目录存在 `wterm-linux-<version>-<build>-x64/arm64.tar.gz`，同时校验两架构 ELF、bundle 结构与版本字符串，并生成包含 Linux 行的 `SHA256SUMS.txt`。
- 下载 Release 附件后应 `shasum -a 256 -c SHA256SUMS.txt`，核对 IPA `CFBundleShortVersionString`/`CFBundleVersion`，APK 版本字符串和 ABI 库（`lib/arm64-v8a/libapp.so`、`armeabi-v7a`、`x86_64`）。
- **macOS runner 容量问题**：GitHub 托管 macOS runner 有时会在排队中取消 `validate`/`apple-release`/`publish`（曾多次出现在标签构建）。处理顺序：
  1. `gh run rerun <run-id> --failed` 重跑被取消的任务；
  2. 若构建任务均成功但 `publish` 持续因 runner 取消，可下载该次 run 的 artifacts（`gh run download <run-id> -D <stage>`），按 publish 步骤在本地组装 `release/`、运行 `scripts/verify-release-artifacts.sh`，然后 `gh release create --draft`、`gh release upload ... --clobber`、`gh release edit <tag> --draft=false --latest`；发布后再次下载附件复核 SHA256。1.1.41 曾用此方式完成。

### 5.3 Android 固定签名（重要）

- 1.1.21 起使用仓库外的长期 release keystore：
  - `~/.config/wterm-signing/wterm-release.jks`
  - `~/.config/wterm-signing/password.txt`
  - 本地忽略的 `android/key.properties` 指向它们
- GitHub Secrets：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`（`wterm`）、`ANDROID_KEY_PASSWORD`。
- 预期证书 SHA-256 指纹：
  `22:AF:14:BD:CC:5E:CA:E7:27:6E:63:2A:65:41:8A:45:CF:0B:7E:62:B8:8B:55:87:8B:69:38:5F:59:99:AC:C7`
  仓库参考文件 `scripts/android-signing-fingerprint.txt`，CI 用 `apksigner` 校验。
- **绝不可轮换/丢失此密钥**，否则已安装用户无法覆盖升级。请所有者备份 keystore 与密码；绝不可提交。标签构建强制 release 签名（`WTERM_REQUIRE_RELEASE_SIGNING=true`）。
- 1.1.20 及以前为一次性 debug 签名，旧用户第一次升级到 1.1.21+ 需备份后卸载重装一次。

---

## 6. 已完成的主要能力与最近迭代

完整时间线见 [STATUS.md](STATUS.md)；功能对照见 [CLOUDTERM_FEATURE_AUDIT.md](CLOUDTERM_FEATURE_AUDIT.md)。

- 连接/认证：SSH 密码、加密私钥、键盘交互/MFA、SSH 证书、跳板路由、HTTP CONNECT/SOCKS5 代理、本地/远程/动态端口转发、主机指纹阻断。
- 终端/工作区：多标签/分屏/拖拽重排、会话恢复、输入广播、搜索、高亮、tmux、系统监控、独立窗口、深链接、托盘与全局快捷键。
- 文件/传输：SFTP 浏览/编辑/权限、上传/下载队列、取消与重试、目录递归、ZMODEM、移动端分享面板、iOS/Android 文件夹上传、Android SAF 导入取消、移动端文件夹 ZIP 打包、临时文件延迟清理。
- 预览：文本/Markdown/图片/PDF/OOXML；SVG 内嵌；AVIF/HEIC/HEIF 通过 Apple ImageIO 与 Android BitmapFactory 解码为 PNG 内嵌，解码不可用回退系统应用/分享。
- 安全：SQLCipher 保险库、iOS/macOS/Windows/Android 快速解锁、Android 隐私遮罩、命令历史加密与敏感输入排除、AI 只读白名单与上下文脱敏、更新包 SHA256 与架构选择。
- 终端/侧栏：右侧统一侧栏（文件/监控/AI/后台终端/tmux）；顶部普通后台终端快捷按钮已移除，仅保留 MCP 后台终端入口；终端工具栏与窗格菜单打开侧栏面板而非弹窗；顶部标签显示主机名，分屏显示聚合窗口；AI 支持 OpenAI 兼容多服务商、全终端上下文、当前/后台终端执行与高危命令强制审批。
- 同步：GitHub 私有仓库端到端加密同步、冲突审阅、密钥轮换、自动同步、版本历史恢复；左下角同步按钮打开紧贴按钮的浮动状态弹窗，完整同步设置在 设置 → 同步 → GitHub 同步设置；自动与手动同步共用后台单任务，浮窗/设置可随时关闭等待，完成后提示结果。
- 1.1.63 macOS 钥匙串单容器：`WTermSecureStorage` 将 7 个 `flutter_secure_storage_service` 旧项惰性迁移到单个 `W Term 安全存储` 容器项，后续启动/更新最多一次授权（稳定证书下零弹窗）。
- 1.1.62 更新与命令可见性：
  - macOS 更新下载 DMG 自动移除 `com.apple.quarantine`（原生 `removexattr` + xattr 回退），避免替换 App 后被 Gatekeeper 拦截；CI 支持 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD` 稳定签名证书并校验 SHA-256 指纹（`scripts/macos-signing-fingerprint.txt`），未配置时回退临时自签名。
  - 终端右上角可折叠 **AI / MCP 执行记录** 浮层显示命令来源、命令、状态与输出预览；AI 自动诊断/后台执行与 MCP `run_command`、kill、Docker、tmux 操作统一进入 `BackgroundTerminal` 记录与后台面板，不向 shell 注入字符。
- 1.1.60–1.1.61 MCP 与外部链接：
  - 本地 MCP Server（Streamable HTTP `/mcp`、SSE `/sse`、回环地址 + Bearer 令牌），当前窗口/后台 AI 终端、顶部后台按钮与前台接管（同一会话 ID/连接保持）；
  - MCP 工具覆盖终端读写/命令、SFTP 读写/目录、片段、进程/Docker、tmux、端口转发、主机、GitHub 同步与 prompts；危险操作返回 `requiresConfirmation` + 一次性 `confirmation_token` 给调用方 AI 向用户确认后重试，设置可切换无需审批模式；主机指纹与交互认证仍由 W Term 原生确认；
  - 外部 SSH 链接支持 `ssh://`、Xshell、iTerm2，一次性凭据仅内存、不自动保存，匹配已保存身份或弹窗确认后临时连接；macOS/Windows/Linux 协议注册。
- 最近 1.1.33–1.1.44 重点：
  - 标签/主机单击移除双击判定延迟；双击统一系统 300 ms；
  - 隐藏标签停止光标闪烁、状态采样、会话信息重绘；分割线改用终端主题背景/细线；
  - 终端目录路径点击直接打开文件面板跳转；
  - 默认开启文件面板跟随终端目录；
  - 移除自动 shell 探测/OSC 7 注入与提示；改为被动解析常见提示符（`user@host:/path#/$`、`~/path$`、`[user@host /path]$`）+ 静默 `pwd` 解析 `~`，**不向终端发送任何命令**；
  - Windows 空白标题栏/侧栏拖动、双击最大化、关闭按钮直连确认并先隐藏窗口；Windows 独立终端窗口标题栏控制；
  - Android SAF 文件夹导入可取消；ZMODEM 文件名清洗；移动端分享临时文件延迟清理；AVIF/HEIC 系统回退。
- 可选功能：远端动态补全（默认关闭；仅固定只读 `git for-each-ref`/`docker ps` 查询，`git -C` 使用终端 OSC 7 目录并 shell 转义，30 秒缓存、单查询限流，设置随加密设置同步）。

---

## 7. 明确边界、已知限制与待真机验收

**用户明确延期/不在范围（不要自行开发为当前目标）**
- Cloud Term 云账号、组织/团队共享与角色权限、SSH 公钥目录、审计日志、多端在线状态。
- Gist / S3 等其它同步后端、Web 端。
- Flutter 渲染器的 WebGL/DOM 切换（不适用于当前应用形态）。

**设计边界/已知限制**
- 未加引号的含空格终端路径不自动识别（存在歧义，保留选中文本/右键预览）。
- 上传/下载队列不跨应用重启恢复（SSH 会话与安全作用域无法跨进程恢复）；重试只重试失败项。
- 提示符目录解析只覆盖常见含路径的提示符；不包含路径的 PS1、特殊框架/全屏程序内无法推断，此时文件面板保持上一目录/主目录。**不要重新引入自动向终端发送探测/钩子命令**（用户明确反对终端出现这些命令回显和自动提示）。
- Windows/Linux 无内置 AVIF/HEIC 解码器时回退系统应用/分享；Windows 依赖系统 HEIF/AVIF 扩展是否安装。
- 命令历史只记录主机与用户，不含远端机器 IP/来源字段；旧版快捷键同步载荷仅迁移未自定义的默认组合。
- Linux：已交付 Ubuntu 24.04 x64 / arm64 tar.gz（1.1.53 追加、1.1.54 起随常规 Release 发布），保留系统标题栏与系统输入法，不支持自动切英文与全局显示快捷键；构建/打包/CI 与 arm64 Xvfb 启动冒烟已验证，但尚未进行 Ubuntu 桌面实机交互验收（输入法、托盘、窗口管理器、通知、独立窗口、更新包替换等）；不得声称 Linux 已通过真机验收。外部 SSH 协议在 Linux 为非单实例唤起（新进程/窗口），Windows 转发到已运行实例，macOS 由系统 URL Scheme 分发。

**需要真机/真实环境验收（自动化/CI 不能替代）**
- Android：真实 SAF 目录（本地/云盘）复制速度、4 GB/2000 项限制提示、取消/缓存清理、ZIP 分享落地、指纹/面部/虹膜解锁、应用内 APK 安装/覆盖升级、隐私遮罩、分享面板保存、原生抽屉动画/边缘滑动。
- Windows：标签栏空白/侧栏拖动、独立窗口标题栏、关闭按钮响应、最大化/还原/多显示器/触控板、物理键盘/中文输入法、自动更新安装。
- Apple：Touch ID/Face ID、iPad 多窗口共享保险库与最后窗口关闭锁定、iOS 抽屉手势、签名/真机安装。
- 真实 SSH/代理/转发/跳板、GitHub 双设备同时同步与冲突、弱网/后台/外接键盘、至少四周日用。
- 真实外部 AI 客户端接入 MCP、调用方确认令牌交互、无需审批模式；真实浏览器/堡垒机唤起 `ssh://`/`xshell://`/`iterm2` 协议、Windows/macOS/Linux 注册后的单实例转发与一次性凭据连接。
- 提示符解析在 bash/zsh/fish 及自定义 PS1 下的实际识别；文件面板默认跟随与手动关闭的交互手感。

---

## 8. 推荐继续开发方式

1. **多轮本地开发再触发 Action**：用户明确希望先累积多轮改动与测试，避免每改一行就构建/等待。建议本地一次完成 2–5 个相关改动，跑 `flutter analyze` + `flutter test`（必要时本地 macOS/iOS 编译），再统一提交到 main 触发一次分支构建。
2. **分支构建全绿后再打标签**：`git tag -a v<version> -b?` 实际命令为 `git tag -a v<version> -m "W Term <version>" && git push origin v<version>`。标签构建才会执行 `apple-release` 与 `publish`。
3. **版本同步清单**：`pubspec.yaml`、`lib/app/update_checker.dart`、`README.md`、`docs/STATUS.md`、`docs/CLOUDTERM_FEATURE_AUDIT.md`、`docs/DEVELOPMENT_ROADMAP_1.1.md`、新建 `docs/RELEASE_NOTES_<version>.md`。发布后把 Release 证据和验证结果写入 STATUS，并修正审计/路线图中过时描述。
4. **发布后复核**：下载全部附件 + SHA256SUMS（当前 9 项，含 Linux x64/arm64），核对 IPA/APK 版本与 APK ABI/dex，确认 APK 固定签名指纹与 Linux ELF 架构/版本字符串；在 STATUS 记录 Release 链接与验证结果。
5. **避免破坏已有体验的约束**：
   - 不要向终端自动输入任何 shell 命令/钩子（用户明确要求）；
   - 保留原生控件与手势（macOS AppKit 红绿灯与原生窗口拖动、原生 `Scaffold.drawer`、系统分享面板）；
   - 不合并/删减两个顶部栏（标签栏 + 工具栏），不浪费工作区垂直空间；
   - 标签单击/主机单击/拖动必须保持即时响应；
   - 分屏线使用终端主题配色，不要恢复浅色宽条；
   - 隐藏标签暂停后台重绘/采样；
   - 本地测试/构建生成的 Podfile、xcconfig、pbxproj 改动提交前 revert；
   - 提交前检查 `git status`，不要误提交任何密钥、token、真实主机配置或生成产物。
6. **建议下一步优先级**（在无真实设备反馈前均为可选优化）：
   - 在更多 PS1 格式/多行提示符下增强被动目录解析，或提供不产生终端回显的其它只读方式（不得注入命令）；
   - 进一步降低多标签/多分屏的 IndexedStack 构建成本（先测量再改）；
   - 为 Windows 独立窗口/关闭/拖动和文件面板跟随补充真机验收记录；
   - 若用户提供真实设备反馈，优先修复实际故障，不盲目追加功能。

---

## 9. 交接检查清单

- [ ] 已阅读 `docs/STATUS.md` 最新 10 个版本记录与 `docs/CLOUDTERM_FEATURE_AUDIT.md` 的“仍未完成”段。
- [ ] `git status` 仅有预期改动；未跟踪的 `ios/Podfile`、`macos/Podfile` 等本地产物不提交。
- [ ] 版本三处同步；release notes 已创建；README/docs 已同步。
- [ ] `flutter analyze`、`flutter test` 通过；Rust 未改则注明未改，改则完成 fmt/clippy/test。
- [ ] main 分支构建（validate/windows/android）成功后再打 `v*` 标签。
- [ ] 标签构建的 `apple-release` 与 `publish` 成功，或按 5.2 的 runner 取消回退流程本地校验并发布，随后下载 Release 附件复核。
- [ ] 未向终端添加自动命令/提示；未提交密钥或真实数据；未擅自启用被延期的云端范围。
