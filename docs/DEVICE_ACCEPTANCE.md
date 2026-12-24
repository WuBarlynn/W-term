# 真机验收矩阵（D3）

更新日期：2026-12-23。当前环境只有本地 macOS 构建机与 GitHub Actions CI，没有可用的 Windows x64、iPhone/iPad、Android、Ubuntu 桌面真机或隔离弱网测试网络；下表中所有真机流程均标记为 **未执行（环境受限）**，不以 CI 构建、模拟器、容器或单元测试替代真机结论。

| 环境 | 必测流程 | 结果 | 记录内容 |
| --- | --- | --- | --- |
| macOS Apple Silicon | 原生窗口按钮、拖动、独立窗口收回、输入法、Touch ID、Finder 拖入、浅深切换 | 未执行（环境受限） | 系统与架构、窗口尺寸、操作前后截图、焦点是否误切 |
| macOS Intel | 同上，DMG 安装/启动/版本显示 | 未执行（环境受限） | 架构 `x86_64`、DMG 挂载与版本、Intel 真机运行 |
| Windows x64 | 空白标题栏和侧栏拖动、最大化/还原、独立窗口关闭、多显示器 DPI、中文输入与自动切英文布局、安装与更新 | 未执行（环境受限） | 窗口缩放、实际关闭响应、异常提示；安装仅在获准测试环境验证 |
| iPhone | 边缘抽屉、软键盘、安全区域、系统分享、目录选择、Face ID、后台后返回 | 未执行（环境受限） | 方向、键盘状态、授权释放、是否错误重连或丢失输入 |
| iPad | 分屏尺寸、外接键盘、第二窗口、共享解锁、关闭最后窗口 | 未执行（环境受限） | 每个窗口可见主机、锁定状态、变更传播 |
| Android | 本地/云盘 SAF、取消、缓存回收、ZIP 分享、生物识别、隐私遮罩、安装器覆盖升级 | 未执行（环境受限） | 提供方、数据规模、空间变化、权限结果、测试设备签名升级 |
| Ubuntu 24.04 x64 / arm64 | 解压运行、GTK 标题栏/窗口管理器、X11/Wayland、系统输入法、托盘、系统通知、独立窗口收回、`xdg-open`、更新包与依赖提示 | 未执行（环境受限；仅 arm64 容器 Xvfb 启动冒烟与包结构校验） | Ubuntu 版本、架构、桌面环境、安装依赖、输入法与托盘表现、窗口缩放/多显示器 |
| 隔离弱网/双客户端 | 连接中取消、目录回包乱序、传输断线、冲突审阅、发布中断后恢复 | 部分自动化（未真机） | 自动化覆盖见下；真实弱网时延、丢包、重连与双设备最终状态未执行 |

## 已执行的自动化替代证据

- Flutter 全量测试与 `flutter analyze`（当前 512 项通过）。
- Rust 库测试（132 通过 / 20 忽略）、`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings`。
- `scripts/test-core.sh`：隔离回环 SSH/SFTP 夹具、Probe/代理/跳板/转发/SFTP/交互认证/终端正常 EOF 尾帧测试。
- `scripts/test-vault-bridge.sh`：SQLCipher 保险库桥接。
- 主分支与标签 GitHub Actions：macOS/iOS 模拟器构建、Windows Release + 安装器冒烟、Android APK 结构与固定签名指纹校验、Linux x64 / arm64 构建与包结构/ELF/版本字符串校验、发布附件校验与 `SHA256SUMS.txt`。
- Linux 补充：arm64 包在 Ubuntu 24.04 arm64 容器（Xvfb + D-Bus）通过 `ldd` 与 12 秒启动冒烟。
- 右侧栏状态/面板切换/悬浮拉手、监控解析与渐进刷新/悬停提示/网卡对齐/`ps` 过滤、AI 审批/预设/全上下文/思考回传/Enter 发送/侧栏布局、后台终端记录/未读、tmux 会话解析/新建、终端按钮路由由 `test/right_sidebar_test.dart`、`test/system_metrics_test.dart`、`test/system_monitor_panel_test.dart`、`test/ai_assistant_test.dart`、`test/ai_assistant_panel_test.dart`、`test/background_terminal_test.dart`、`test/tmux_sessions_test.dart`、`test/terminal_pane_input_route_test.dart` 覆盖；同步状态浮窗/同步设置/入口位置/浮窗锚定/后台同步关闭续跑/完成提示/窄屏/历史恢复由 `test/sync_status_popover_test.dart`、`test/workspace_layout_test.dart`、`test/sync_dialog_test.dart` 自动化覆盖；macOS 钥匙串单容器迁移由 `test/secure_store_test.dart` 覆盖；AI/MCP 终端执行记录浮层由 `test/background_terminal_test.dart` 覆盖；真实 macOS Gatekeeper 更新替换流程与稳定签名证书 Secret 下的标签构建仍需实机/发布验收；MCP 协议分发/工具确认令牌（单次使用、参数绑定）/无需审批模式/HTTP 认证/后台终端弹窗由 `test/mcp_server_test.dart` 覆盖，外部 SSH 链接（`ssh://`、Xshell、iTerm2 与启动参数）解析由 `test/deep_links_test.dart` 覆盖；真实 GitHub 双设备、各平台浮窗操作手感、外部 AI 客户端 MCP 连接与真实浏览器/堡垒机协议唤起仍需实机验收；检查更新 403 回退、发布 Atom/附件 HTML 解析与限流跳过由 `test/update_checker_test.dart` 本地 HTTP 测试覆盖，各平台真实代理/企业网络下的更新流程仍需实机验收；1.1.64/1.1.65 的手机状态保持/抽屉/边距/第二行快捷键与 10 次聚焦面板循环由 `test/state_retention_test.dart` 覆盖，广播确认快照与深链接预填由 `test/handoff_scope_test.dart` 覆盖，macOS 未知版本/损坏容器/写入失败由 `test/secure_store_test.dart` 覆盖，主机编辑三方合并与文件夹原子追加由 `rust/src/api/vault.rs` 单元测试覆盖；真实输入法、键盘起落与小高度压力仍需真机验收；1.1.66 的手机有效行数（横屏 874×402/键盘 230、667×375/键盘 220）、窄分屏（402 宽 50/50）、面板归属/首次收起、聚焦覆盖面板退出与代理重试由 `test/state_retention_test.dart`、`test/host_editor_safety_test.dart` 覆盖，GitHub 长历史核对由 `rust/src/sync/github/tests.rs` 覆盖，真机仍需复测。 AI 对话按主机绑定与旧对话迁移由 `test/ai_history_test.dart`、`test/ai_assistant_panel_test.dart` 覆盖，真实双设备同步后的会话归属仍需实机复测。

## 真机执行要求

1. 在真实设备与获准测试环境安装对应 Release 产物，按上表逐项记录结果（通过 / 失败 / 未执行 / 环境受限）。
2. 覆盖深色/浅色主题、默认与放大字号、外接键盘、后台恢复和更新覆盖安装。
3. 发现失败项时记录复现步骤与设备环境，再进入下一版本修复；不得用模拟器结果替代。
