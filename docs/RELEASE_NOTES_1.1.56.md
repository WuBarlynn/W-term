# W Term 1.1.56 发布说明

W Term 1.1.56（构建 189）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 右侧统一侧边栏：原文件面板、系统监控、AI 助手、后台终端与 tmux 统一到右侧栏，使用紧凑图标标签切换；隐藏时不再留下 44px 文件栏或白色占位，改为右边缘半贴合的悬浮拉手与侧栏头部隐藏按钮，点击后可完全隐藏/恢复，并保留上次打开的面板与面板状态。宽屏保持可拖拽调宽，窄屏占满窗口。
- 系统监控卡片：侧栏内以卡片展示 CPU、内存、负载、根分区、SSH 延迟实时曲线、网卡流量、Top 进程（PID、命令、CPU%、内存%，支持复制/结束 PID）与 Docker 容器列表（状态点、镜像、状态、实时 CPU/内存占用，支持确认后重启/停止）；每 5 秒刷新。
- AI 助手侧栏与顶部按钮：顶部会话栏新增 AI 助手按钮与后台终端按钮；AI 侧栏默认读取整个终端缓冲区（可切换为仅最近行数）并在发送前遮蔽敏感信息；新增 OpenAI 兼容服务商预设：OpenAI、DeepSeek、通义千问、Moonshot / Kimi、智谱 GLM、Google Gemini（OpenAI 兼容）、SiliconFlow、OpenRouter、Ollama（本机）及自定义。
- AI 命令执行与审批：AI 生成的命令可在当前终端直接执行，或在后台终端执行（独立 SSH 通道，不占用标签页/窗口，由顶部终端按钮或 AI 面板按钮打开，可查看输出、手动输入与清空）；高危操作（删除、停止/重启服务或容器、重定向、管道组合、sudo、挂载、权限修改等）无论权限模式如何都必须强制审批。
- 顶部标签命名：标签显示主机名称而非 IP（自定义重命名优先）；分屏标签显示“聚合窗口 · N 台主机”；用户名与 IP 仍显示在终端工具栏。
- 其余功能与 1.1.55 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容；AI 设置中的旧配置继续可用，新增可选的“读取全部终端内容”开关默认开启。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 473 项测试与 `flutter analyze` 通过（新增右侧栏状态/布局、Top 进程与 Docker 解析、AI 服务商预设与高危审批、全终端上下文、后台终端记录与面板、终端按钮路由等测试）；Rust 核心本轮未改动。
- 主分支 CI `50713085372` 与标签工作流 `50715724073` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`，重新下载后 SHA-256 全部通过，IPA 版本 1.1.56 (189)，APK 含 classes.dex 与三 ABI Rust 核心库。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。右侧栏、监控卡片、AI 后台终端与高危审批已由 Flutter 自动化测试覆盖，但真实桌面窗口布局、真实模型接口与真实 GitHub/SSH 会话仍需实机验收。
