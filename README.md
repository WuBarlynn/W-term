# W Term

W Term 是一个基于 Flutter + Rust 的跨平台 SSH / SFTP 工作区，支持 macOS、iOS / iPadOS、Windows、Android 与 Ubuntu Linux（x64 / arm64）。界面使用 Flutter，连接、认证、终端流、传输与本地保险库由 Rust 核心处理。

当前版本：**1.1.67 (200)**。

## 功能

### 连接与认证

- SSH 密码、加密私钥、键盘交互 / MFA、持久交互式身份。
- SSH 证书导入与登录。
- 主机指纹在认证前确认，指纹变化默认阻断。
- 多级跳板路由，逐跳指纹、MFA、取消与整链清理。
- 命名 HTTP CONNECT / SOCKS5 代理，支持继承、指定与直连。
- 本地 `-L`、远程 `-R`、动态 SOCKS5 `-D` 端口转发与设备本地规则。
- 主机文件夹（支持拖拽移动、与 Cloud Term 一致的内置/在线图标）、标签、收藏、搜索、备注、启动命令与环境变量（连接时静默 SSH env 请求，失败回退 shell 导出）。
- CSV/TSV、PuTTY、SecureCRT、MobaXterm、Xshell、Excel 主机导入。
- 外部 SSH 链接协议：支持浏览器/堡垒机传入 `ssh://`、Xshell（`xshell://` / `xshell://open?url=...`）与 iTerm2（`iterm2:/command?c=ssh ...` / `iterm2://ssh://...`）链接；解析主机、端口、用户名与一次性密码/Token（仅内存，不自动保存），匹配已保存主机身份或弹窗确认后以临时连接建立会话。macOS、Windows 安装器与 Linux 桌面项注册对应协议处理器。

### 终端与工作区

- 多标签、重命名、排序、关闭隔离。
- 标签拖拽分屏、嵌套分屏、双窗格与四宫格布局。
- 窗格标题拖动重排，分隔条自由缩放，双击恢复均分。
- 窗格拆回标签、拆分全部窗格、关闭单个窗格。
- iPad 多窗口：工作区可新建独立场景窗口，新窗口共享已解锁保险库；最后一个窗口关闭时锁定。
- 会话 / 视图分离，断线原位重连，布局恢复。
- 输入广播：当前标签或全部已连接会话。
- 终端搜索、复制 / 粘贴、右键菜单、选中即复制。
- 关键字高亮、链接自动下划线与 Cmd/Ctrl+点击打开；点击目录路径会切到对应会话并打开文件面板。
- 终端 AI 助手，支持 OpenAI 兼容端点、只读命令工具、Markdown 回复、历史对话本地加密保存与 GitHub 同步、JSON 导出导入；AI 配置跨平台共享同步。
- tmux 管理、系统监控、进程与端口查看。
- 命令补全、命令历史、固定命令条与宽屏右侧 Dock。
- 本地 PTY 终端。
- macOS / Windows / Linux 独立终端窗口与收回。
- 右侧统一侧边栏：文件、系统监控、AI 助手、后台终端与 tmux 面板；右侧隐藏按钮与边缘悬浮拉手可完全隐藏/恢复，不再保留收起后的文件侧栏占位。
- 系统监控侧栏卡片：CPU/内存/负载/磁盘/SSH 延迟、实时曲线、网卡流量、Top 进程（PID/CPU/内存）与 Docker 容器实时状态/CPU/内存占用。
- AI 助手侧栏与终端工具栏入口：支持 OpenAI 兼容多服务商（OpenAI / DeepSeek / 通义 / Kimi / 智谱 / Gemini / SiliconFlow / OpenRouter / Ollama 等）；读取全部终端内容（可切换最近行数）；可在当前终端执行或在后台终端执行，后台终端不占用标签页，可通过右侧栏“后台”面板或 AI 面板菜单打开查看与手动输入；顶部不再显示普通后台终端快捷按钮（保留 MCP 后台终端入口）；高危操作强制审批。
- 顶部标签显示主机名称（自定义名称优先），分屏标签显示“聚合窗口 · N 台主机”；用户名与地址仍在终端工具栏显示。
- 手机排版：竖屏与横屏都使用主机抽屉，右侧栏在手机上覆盖显示；第二行 44 高，承载文件、侧栏、广播、停止与更多菜单（横屏第一行 38），横屏把 `Esc / Tab / Ctrl-C / Ctrl-D / Ctrl-L / 方向键` 并入第二行，竖屏保留底部快捷键栏；终端与工具栏之间为低对比分隔线，聚焦模式、面板开关与横竖屏旋转不重建终端，撰写草稿、焦点、选区与回滚位置保留；手机终端四边留白更紧凑，AI / MCP 执行记录收进第二行。

### 文件与传输

- SFTP 浏览、路径编辑、上传、下载、重命名、删除、权限管理；文件面板跟随终端当前目录：优先使用 OSC 7，未启用时被动解析常见提示符（`user@host:/path#`、`~/path$`、`[user@host /path]$`），不向终端发送任何命令。
- 拖拽上传开关、单文件大小上限、覆盖 / 自动重命名 / 跳过冲突策略。
- 多选与目录递归下载，跨标签下载队列。
- 文件夹上传：桌面与移动端均提供文件夹选择器；Android 经系统目录选择器复制到应用缓存后上传，复制期间可取消并清理临时目录；桌面同时支持拖拽。
- iOS / Android 的单文件与批量下载、ZMODEM 接收、保险库备份和私钥导出统一使用系统分享面板；移动端批量选择含文件夹时先下载并打包为 ZIP 再分享，可取消；分享成功的临时文件延迟 15 分钟清理，避免接收应用尚未读完。
- 文本编辑与文本、图片、Markdown、PDF、OOXML 文档预览；系统级文件可直接交给系统应用或分享面板打开。
- 目录跟随终端 OSC 7 上报，支持 bash / zsh / fish 与自动探测。
- ZMODEM `rz` / `sz` 传输入口。

### 效率与扩展

- 加密命令片段、标签筛选、内置精选命令与在线市场。
- 固定命令按主机或主机标签绑定。
- 全屏设置工作区，终端外观、插件、固定命令、关键词高亮、AI 配置与 AI 对话历史随 GitHub 加密同步。
- 桌面端内置本地 MCP 服务（Streamable HTTP / SSE，仅回环地址 + Bearer 令牌）：外部 AI 可读取当前窗口终端、创建后台 MCP AI 终端、从顶部按钮打开到前台接管（同一会话保持有效），并使用主机、SFTP 读写（写文件等需确认）、命令片段、tmux、端口转发、基础监控与 GitHub 同步管理工具。危险操作不在 W Term 弹窗，而是返回 `requiresConfirmation` 与一次性 `confirmation_token` 给调用方 AI，由其向用户确认后以相同参数重试；设置中可切换无需审批模式。详见 `docs/MCP.md`。
- AI / MCP 命令可见性：AI 助手与外部 MCP 在终端执行的后台命令记录在对应终端右上角的可折叠 **AI / MCP 执行记录** 浮层（来源、命令、执行状态与输出预览），并同步显示在右侧后台面板；MCP 的 `run_command`、进程、Docker 与 tmux 操作进入同一记录，不向交互式 shell 提示符注入字符。点击浮层可展开，或打开后台终端查看完整输出。
- macOS 更新修复：应用内下载的更新 DMG 打开前会移除 `com.apple.quarantine` 隔离属性，避免从挂载镜像替换后 Gatekeeper 提示应用无法打开；CI 支持通过 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD` 使用稳定签名证书并校验 SHA-256 指纹（默认回退临时自签名）。
- macOS 钥匙串访问精简：新增 `WTermSecureStorage`，将应用原本分散在约 7 个 `flutter_secure_storage_service` 钥匙串项中的设置合并到单个 `W Term 安全存储` 项；旧钥匙串项在首次读取时惰性迁移并写入单容器，后续启动与更新不再逐个请求授权（签名身份变化时最多一次，同一稳定证书下不再弹窗）；其他平台保持原有存储实现。
- 首次启动五步引导、收藏连接菜单与数字快捷键、终端路径 Cmd/Ctrl+点击预览（支持引号包裹的含空格路径）。
- 工作区偏好：紧凑标签栏、收藏连接菜单开关、点击标签定位连接、启动恢复布局、会话与机器信息显示。
- 分享为图片支持终端窗口、渐变卡片、极简纯色模板，以及行号、水印和自定义标题。
- 顶部实时状态栏显示 SSH 延迟、CPU、内存、负载与根分区磁盘占用；终端可设置光标样式与闪烁、字号、行高、字重、底部留白与回滚行数。
- 快捷键页可录制/禁用/恢复连接、标签、搜索、文件面板、片段、历史、设置、清空与字号快捷键，并提供 GNU Readline 速查；分享图片支持完整终端文本导出。
- 界面主题可跟随终端配色；提供深色/浅色/浅色+深色终端预设；右键直接粘贴可开关。
- Office 文本预览提供系统应用打开入口，用原应用查看原始排版。
- ZMODEM rz/sz 与真实 lrzsz 双向互操作通过，使用本地修补的协议流控；接收文件名会清洗控制字符、Windows 非法字符并限制长度。
- 系统监控支持 Linux 网卡上下行采样、停止/重启 Docker 容器、复制 PID 与端口协议/回环筛选；左下角同步按钮显示 GitHub 同步状态，点击打开浮动状态弹窗。
- 工作区可显示底部撰写栏，编辑多行命令并发送到当前输入目标；可开启会话信息（用户名、主机、连接时长）与机器信息（远端系统、内核、主机名）行。
- 上传/下载队列显示字节级进度与百分比；上传失败项可在同一主机的其他会话中重试。
- 终端路径悬停显示下划线；选中文本后自动显示划词快捷菜单（复制、固定、片段、分享，按选区显示 JSON/IP），可单独关闭或在插件设置中裁剪按钮。
- 分享图片可复制到系统剪贴板，使用自建原生通道、Windows 系统接口，Linux 通过 `wl-copy` / `xclip`。
- 图片预览支持 PNG/JPEG/GIF/WebP/BMP/SVG，macOS/iOS/Android 另支持通过系统解码器内嵌 AVIF/HEIC/HEIF（转换为 PNG 预览，50 MB 上限）；解码不可用的平台（如 Windows/Linux 或旧 Android）自动交给系统应用/分享打开；SVG 上限 10 MB；任务通知阈值可在 3–3600 秒间设置。
- 关键字高亮支持按主机标签匹配的正则规则，并随加密设置同步。
- 在线字体库安装开源编程字体；上传队列跨标签保留。
- 终端字体默认 Menlo（Linux 默认 JetBrains Mono），Windows 默认启用硬件键盘输入。
- 命令完成通知，支持 OSC 133 精确完成标记与系统通知。
- 8 套内置矢量背景皮肤、半透明毛玻璃界面与深色/浅色/浅色界面+深色终端三组预设，支持上传背景图创建自定义皮肤。
- 外观设置：内置配色、自定义终端 16 色主题、字号、行高、字重、界面 / 终端 / CJK 字体；支持上传背景图创建自定义皮肤（底色、主色、色罩、终端主题），随 GitHub 设置同步。
- 内置 JetBrains Mono、Noto Sans SC，支持系统字体枚举、本地字体导入与 URL 安装。
- 插件开关：JSON 格式化（按选区自动识别，可复制缩进或单行压缩结果）、IP 归属查询（ASN/经纬度、内网本地判定、24 小时缓存与断网回退）、文件预览、命令补全、任务通知；可选远端动态补全（默认关闭），在 git 分支操作与 docker 容器操作中通过固定只读查询提示远端分支/容器名，缓存 30 秒。
- `wterm://connect` 与外部 SSH 协议链接（Linux 作为启动参数）、桌面托盘（保存连接、设置与同步入口）、全局显示快捷键（macOS / Windows）；Windows/Linux 关闭时询问是否保留布局。详见 `docs/EXTERNAL_SSH_LINKS.md`。

### 安全与同步

- 命令历史不记录手动输入与密码提示；仅记录应用明确发送的命令，使用系统安全存储密钥进行 AES-GCM 加密，旧明文历史需选择迁移或删除。
- AI 自动执行仅限参数受限的诊断命令；终端上下文、用户问题与工具输出在发送模型前遮蔽可识别凭据/私钥/Token，并提供上下文预览与完全访问风险提示。
- SQLCipher 加密保险库，主密码解锁，支持 Touch ID / Face ID / Windows Hello 与 Android 指纹、面部或虹膜快速解锁，以及启动自动解锁开关。
- Android 应用切换时显示隐私遮罩；生物识别系统面板期间不触发，避免解锁后残留。
- 加密身份、主机、片段与文件夹统一存储。
- 本机自动加密备份与手动导出 / 恢复。
- GitHub 私有仓库端到端加密同步，支持冲突审阅、密钥轮换、自动同步与版本历史恢复；恢复以新提交写入，不强制推送。左下角同步按钮打开紧贴按钮的浮动状态弹窗（立即同步 / 恢复待处理 / 审阅冲突 / 版本历史）；同步在后台任务执行，可关闭浮窗或设置继续等待，完成后提示结果。完整同步设置与自动同步开关位于 设置 → 同步 → GitHub 同步设置。检查更新在 GitHub API 限流时自动回退到发布 Atom 源与附件页，不再因匿名 API 403 失败。AI 配置作为共享记录跨平台同步；AI 对话历史存入 SQLCipher 保险库并分片同步，支持 JSON 导出/导入。

### 平台与发布

- macOS：自签名 Release、DMG。
- iOS / iPadOS：未签名 IPA。
- Windows：Inno Setup 安装程序与便携包，静默安装 / 卸载。
- Android：固定 release 签名的通用 APK；应用内下载更新，沿用 SHA256 校验并交给系统安装器；1.1.21 起签名保持一致。
- macOS / Windows / Linux / Android 的 GitHub Release 更新检查；macOS 与 Linux 按运行架构选择包。
- Linux（Ubuntu 24.04）：x64 与 arm64 tar.gz 桌面包，保留系统标题栏，使用系统输入法；支持托盘、独立窗口、系统通知与 `xdg-open`；不提供自动切英文与全局显示快捷键。
- Release 门禁校验同一提交的各端产物、版本、DMG / Linux 架构、附件结构、APK 签名指纹与 SHA256；Linux 包作为同一 Release 的附加产物。
- Windows 界面使用微软雅黑，终端与代码区域使用等宽字体回退链。
- MIT License。

## 下载

最新各端安装包与校验文件位于 GitHub Releases：

- macOS：`wterm-macos-<version>-arm64.dmg`（Apple Silicon）、`wterm-macos-<version>-intel.dmg`（Intel）
- iOS：`wterm-ios-<version>-unsigned.ipa`
- Windows：`wterm-windows-<version>-setup.exe`、`wterm-windows-<version>-portable.zip`
- Android：`wterm-android-<version>-<build>.apk`（固定签名；1.1.21 及以后可直接覆盖安装）
- Linux（Ubuntu 24.04）：`wterm-linux-<version>-<build>-x64.tar.gz`、`wterm-linux-<version>-<build>-arm64.tar.gz`
- 每个 Release 同时提供 `SHA256SUMS`。

## 构建

工具链：

- Flutter 3.47.4 / Dart 3.13.3
- Rust 1.98.1
- flutter_rust_bridge 2.13.0
- Xcode（Apple 平台）
- Android SDK 36 / NDK 27.3.13750724（Android 构建）
- macOS 14+ / Apple Silicon 或 Intel，iOS / iPadOS 17+

项目内工具链：

```bash
source scripts/env.sh
flutter pub get --enforce-lockfile
flutter run -d macos
```

Apple 构建：

```bash
scripts/build-macos-signed.sh
scripts/package-macos-dmg.sh
scripts/package-ios-unsigned.sh
```

Windows 通过 GitHub Actions 构建，安装程序配置位于 `installer/wterm.iss`。

Linux（Ubuntu 24.04 x64 / arm64）通过 `.github/workflows/linux.yml` 构建与打包（`scripts/package-linux.sh`）。arm64 由 Ubuntu 24.04 arm64 runner 原生构建，首次会从 Flutter 3.47.4 源码引导 Linux arm64 SDK（官方未提供 Linux arm64 SDK 压缩包）。Linux 主分支验证/标签发布由 `.github/workflows/build.yml` 调用同一工作流。

## 架构

- `lib/`：Flutter UI、工作区、终端视图、文件面板、设置与同步界面。
- `rust/src/api/`：SSH、SFTP、转发、认证、保险库与同步接口。
- `lib/src/rust/`：flutter_rust_bridge 生成绑定。
- `macos/`、`ios/`、`windows/`、`linux/`：平台工程与原生通道。
- `docs/`：功能审计、状态、专题文档与交接记录。

修改 `rust/src/api/` 后重新生成绑定：

```bash
flutter_rust_bridge_codegen generate
```

## 文档

- [交付与继续开发交接](docs/DELIVERY_HANDOVER.md)
- [MCP 服务](docs/MCP.md)
- [外部 SSH 链接协议](docs/EXTERNAL_SSH_LINKS.md)
- [功能审计](docs/CLOUDTERM_FEATURE_AUDIT.md)
- [项目状态](docs/STATUS.md)
- [工作区与分屏](docs/WORKSPACE_TABS.md)
- [跳板路由](docs/SSH_ROUTES.md)
- [交互式认证](docs/SSH_INTERACTIVE_AUTH.md)
- [SSH 代理](docs/SSH_PROXY.md)
- [端口转发](docs/SSH_FORWARDING.md)
- [同步冲突](docs/SYNC_CONFLICTS.md)
- [同步配置](docs/SYNC_SETUP.md)
- [保险库](docs/VAULT.md)

## License

MIT
