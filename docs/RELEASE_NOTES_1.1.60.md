# W Term 1.1.60 发布说明

W Term 1.1.60（构建 193）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 本地 MCP 服务：桌面端解锁保险库后在 `127.0.0.1`（默认端口 18765，占用时自动顺延）启动 MCP Server，同时支持 Streamable HTTP（`/mcp`）和旧客户端 SSE（`/sse` + `/messages`）；使用系统安全存储中的访问令牌认证（`Authorization: Bearer`），仅监听回环地址。设置 → 常规 → **MCP 服务** 可查看地址、令牌、复制连接信息和打开后台终端列表。
- 当前窗口终端能力：`get_active_context` / `read_terminal` / `wterm://windows/main/active-terminal` 读取当前窗口活动标签与会话；支持 `tail`、`scope=visible`、`redact`（默认脱敏）和软换行合并；`send_terminal` / `run_command` 可操作终端/主机，高危命令强制在 W Term 界面审批。
- 后台 MCP AI 终端：`open_terminal` 默认为已保存主机创建真实 SSH 交互终端但不占用标签页；`list_background_terminals`、`wterm://background-terminals` 可查询后台终端与输出预览；`bring_terminal_to_front` 可将后台终端打开到前台。
- 顶部“MCP 后台终端”按钮：会话栏新增 MCP 机器人图标按钮（带数量徽标），实时列出后台 MCP 终端的客户端、主机、连接状态和输出预览；每项支持“打开到前台”和“关闭会话”。打开到前台复用同一 `_Session`/连接对象与终端缓冲，用户可直接接管输入，原会话 ID 不变，MCP 端的 `read_terminal` / `send_terminal` / `run_command` / `list_sessions` 继续可用，不会丢失会话或窗口。
- MCP 工具与资源：提供主机摘要、会话列表、当前上下文、终端读取/输入/命令执行、后台终端管理、远程目录列表与文本读取（≤1 MiB）、命令片段、Top 进程、Docker 容器、内存/负载/磁盘/网卡摘要、同步状态；资源包含 `wterm://windows`、`wterm://hosts`、`wterm://sessions`、`wterm://sessions/{id}/terminal` 与 `wterm://background-terminals`。完整端点与使用说明见 `docs/MCP.md`。
- 安全边界：未知/变化主机指纹仍要求界面确认；高危命令、前台会话关闭要求确认；MCP 不返回主密码、私钥、API Key、代理密码、恢复码或同步令牌；保险库锁定/应用退出/Workspace 销毁时自动停止服务。
- 其余功能与 1.1.59 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容，无数据格式变化。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 493 项测试与 `flutter analyze` 通过（新增 MCP 协议 dispatch/工具与资源读取、HTTP 401/200 认证与 JSON-RPC、后台终端弹窗列表/实时刷新/打开/关闭、终端缓冲 tail/visible 读取测试）；Rust 核心本轮未改动。
- 主分支 CI 与标签工作流通过后发布，Release 附件包含 macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`，重新下载校验 SHA-256、IPA/APK 版本与 APK 签名指纹。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。MCP 协议/工具分发、HTTP 认证、后台终端弹窗和前台接管流程已由自动化测试覆盖，但真实外部 AI 客户端连接、真实 SSH 主机后台终端及多窗口交互仍需实机验收。
