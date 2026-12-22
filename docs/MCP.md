# W Term MCP 服务

W Term 桌面端（macOS / Windows / Linux）在保险库解锁后启动本地 MCP Server，外部 AI 客户端可通过 MCP 使用当前窗口终端、后台 MCP 终端、主机、SFTP、命令片段、tmux、端口转发、基础监控与 GitHub 同步管理能力。

## 连接方式

- **Streamable HTTP**：`http://127.0.0.1:18765/mcp`（默认端口占用时自动顺延，实际端口以界面显示为准）
- **SSE（兼容旧客户端）**：`http://127.0.0.1:18765/sse`，服务端会下发 `/messages?sessionId=...`
- **认证**：请求头 `Authorization: Bearer <访问令牌>`（也支持 `X-WTerm-MCP-Token` 或查询参数 `token`）
- 访问令牌与地址：W Term 主界面 → 设置 → 常规 → **MCP 服务**；弹窗可复制连接信息、切换“危险操作需要确认”与打开后台终端列表。
- 支持方法：`initialize`、`tools/list`、`tools/call`、`resources/list`、`resources/templates/list`、`resources/read`、`prompts/list`、`prompts/get`、`ping`。
- 仅监听 `127.0.0.1`；保险库锁定、应用退出或 Workspace 销毁后服务自动停止。令牌保存在系统安全存储，读取失败时使用本次运行临时令牌。

## 工具

### 工作区与终端

| 工具 | 功能 |
|---|---|
| `app_status` | 版本、平台、MCP 端口、能力与当前确认模式 |
| `list_windows` / `get_active_context` | 当前窗口、活动标签、活动会话与分屏 |
| `list_tabs` | 当前窗口标签及标签内会话 |
| `list_hosts` / `get_host` / `list_identities` / `list_folders` | 已保存主机、身份类型与文件夹摘要（不含凭据） |
| `list_sessions` | 前台会话与 MCP 后台终端、连接/活动/后台状态 |
| `open_terminal` | 为已保存主机打开交互式 SSH 终端；默认 `background=true` 创建后台 MCP 终端 |
| `read_terminal` | 读取当前窗口活动终端或指定会话（含后台 MCP 终端）；支持 `tail`、`scope=visible`、`redact` |
| `send_terminal` | 向指定交互式终端发送输入；高危命令在默认确认模式下返回确认令牌 |
| `run_command` | 通过已有 SSH 连接执行非交互命令并返回输出；高危命令在默认确认模式下返回确认令牌 |
| `list_background_terminals` | 列出 MCP 创建的后台 AI 终端和尾部输出预览 |
| `bring_terminal_to_front` | 把后台 MCP 终端打开为前台标签并聚焦，同一会话 ID 和连接保持 |
| `close_terminal` | 关闭 MCP 后台终端、前台会话或已断开会话（默认确认模式返回确认令牌） |

### 文件与命令片段

| 工具 | 功能 |
|---|---|
| `list_files` / `read_file` | 远程目录列表与文本文件读取（默认 256 KiB，最多 1 MiB） |
| `write_file` | 新建或更新远程文本文件（≤256 KiB；已有文件使用乐观冲突检查） |
| `make_directory` / `rename_path` / `delete_path` | 创建目录、同目录重命名、删除文件/链接/空目录 |
| `list_snippets` / `save_snippet` / `delete_snippet` | 命令片段读写 |

### 监控、tmux 与端口转发

| 工具 | 功能 |
|---|---|
| `list_processes` / `kill_process` | Top 进程读取与受限信号（TERM/KILL/INT/HUP/QUIT/USR1/USR2/STOP/CONT）发送 |
| `list_docker_containers` / `docker_action` | Docker 容器列表与实时占用；支持 start/stop/restart/pause/unpause |
| `get_metrics` | 内存、负载、根分区和网卡计数摘要 |
| `list_tmux_sessions` / `capture_tmux_pane` | tmux 会话列表与指定会话/窗格尾部输出 |
| `create_tmux_session` / `rename_tmux_session` / `kill_tmux_session` | 新建、重命名、结束 tmux 会话 |
| `list_forwardings` / `start_forward` / `stop_forward` | 主机保存的转发规则、活动转发、启动与停止 |

### 主机与同步管理

| 工具 | 功能 |
|---|---|
| `save_host` / `delete_host` | 新增/更新主机元数据（不接收/不返回密码私钥，可绑定已有 `identityId`）与删除主机 |
| `sync_status` | GitHub 同步状态摘要（不含令牌/恢复码/密钥） |
| `run_sync` | 执行一次 GitHub 加密同步 |
| `list_sync_history` / `list_sync_conflicts` | 同步版本历史与待审阅冲突 |
| `resolve_sync_conflict` / `restore_sync_revision` | 按审阅 ID 处理冲突；恢复历史版本（以新提交写入，不强制推送） |

## 危险操作确认（返回给调用方 AI）

默认开启“危险操作需要确认”。W Term 不会为 MCP 工具调用弹出确认对话框，也不会在工具侧替调用方做决定；确认责任返回给调用 MCP 的 AI：

1. 调用方首次调用危险工具（或 `send_terminal` / `run_command` 检测到高危命令）时，工具不会执行，而是返回普通结果（`isError` 非 true），包含：

```json
{
  "structuredContent": {
    "requiresConfirmation": true,
    "tool": "write_file",
    "client": "External AI",
    "confirmationToken": "<一次性随机令牌>",
    "summary": "write_file sessionId=... path=/etc/hosts text=...",
    "expiresInSeconds": 120
  }
}
```

`content[0].text` 同时给出摘要与重试说明。`app_status` 返回 `requiresConfirmation` 表示当前模式。

2. 调用方 AI 必须先用清晰语言向用户说明 `summary` 中的操作并取得同意。
3. 用户同意后，调用方用**相同工具、相同参数**，额外传入 `confirmation_token` 再次调用；令牌绑定工具名与规范化参数、120 秒内有效且只能使用一次。参数变化、令牌过期或重复使用会再次返回新的 `requiresConfirmation` 结果。
4. 始终需要确认的工具：`close_terminal`、`write_file`、`make_directory`、`rename_path`、`delete_path`、`save_snippet`、`delete_snippet`、`kill_process`、`docker_action`、`rename_tmux_session`、`kill_tmux_session`、`start_forward`、`stop_forward`、`save_host`、`delete_host`、`run_sync`、`resolve_sync_conflict`、`restore_sync_revision`。`send_terminal`（`enter` 不为 false 时）和 `run_command` 仅在命令命中高危规则时确认。
5. 这些工具的 `inputSchema` 会额外暴露可选 `confirmation_token` 字段，供调用方重试时填写。

### 无需审批模式

“MCP 服务”弹窗中有持久化开关 `危险操作需要确认`（安全存储键 `wterm.mcp.approval.v1`）：

- 开启（默认）：返回 `confirmation_token`，由调用方 AI 向用户确认后重试。
- 关闭（无需审批模式）：危险工具直接执行，不返回确认要求。适合可信的本地自动化调用。

该开关只影响 MCP 工具确认；首次 SSH 主机指纹确认、指纹变化阻断与交互式认证挑战仍必须在 W Term 界面完成，无法关闭。

## 资源与提示词

### 资源

| URI | 内容 |
|---|---|
| `wterm://windows` | 窗口列表与活动会话 |
| `wterm://windows/main/active-terminal` | 当前活动终端内容（支持 `?tail=N&scope=visible&redact=false`） |
| `wterm://sessions` | 会话列表 |
| `wterm://sessions/{sessionId}/terminal` | 指定会话终端内容（含后台 MCP 终端） |
| `wterm://hosts` | 主机摘要 |
| `wterm://background-terminals` | MCP 后台终端列表与预览 |

### 提示词

- `diagnose_current_terminal`：读取当前窗口终端并诊断问题
- `inspect_background_ai_terminal`：检查后台终端输出并决定是否接管或继续
- `inspect_host_health`：检查指定终端主机的进程、容器与资源状态

## 后台 MCP 终端与前台接管

1. 外部 AI 调用 `open_terminal`（默认后台）时，W Term 在后台建立真实 SSH 交互终端，不占用标签页。
2. 顶部会话栏出现 **MCP 后台终端** 按钮（带数量徽标）；弹窗实时显示每个后台终端的客户端、主机、状态与输出预览。
3. 点击 **打开到前台** 会把同一个会话对象加入前台标签并选中，用户可直接输入接管；不会重新连接或新建会话。
4. 前台接管后原会话 ID 不变，MCP 的 `read_terminal` / `send_terminal` / `run_command` / `list_sessions` 仍然有效；`list_sessions` 中该会话变为 `foreground: true`。关闭标签才真正断开并让 MCP 看到会话消失/结束。
5. MCP 客户端断开或重连不会关闭后台会话；后台会话随 W Term 保险库锁定/应用退出而关闭。

## 安全边界

- 不提供主密码、私钥、API Key、代理密码、恢复码或同步令牌读取接口。
- 首次连接未知服务器指纹仍必须在 W Term 界面确认；指纹变化默认阻止。
- 高危操作通过调用方 AI 向用户确认的 `confirmation_token` 流程控制，可由用户显式切换为无需审批模式；W Term 不提供工具侧确认对话框。
- 写文件限制 256 KiB 且已有文件使用乐观冲突检查；读取文件最多 1 MiB；进程信号、Docker 操作、tmux 目标、端口转发规则 ID 与同步版本格式均做白名单/格式校验。
- `read_terminal` 默认脱敏可识别凭据，仅显式 `redact=false` 才返回原始缓冲。
- **命令可见性**：MCP 的 `run_command`、`kill_process`、`docker_action`、监控采样（进程/Docker/指标）与 tmux 操作通过工作区 `BackgroundTerminal` 执行并记录（来源 `MCP`）；终端窗格右上角可折叠的 **AI / MCP 执行记录** 浮层显示来源、命令、状态与输出预览，右侧后台面板保留完整记录（最多 100 条）；命令通过独立 SSH 通道执行，不向当前交互式 shell 提示符注入字符。
