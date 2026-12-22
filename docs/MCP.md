# W Term MCP 服务

W Term 桌面端（macOS / Windows / Linux）在保险库解锁后启动本地 MCP Server，外部 AI 客户端可通过 MCP 使用当前窗口终端、后台 MCP 终端、主机、SFTP 只读文件与基础监控能力。

## 连接方式

- **Streamable HTTP**：`http://127.0.0.1:18765/mcp`（默认端口占用时自动顺延，实际端口以界面显示为准）
- **SSE（兼容旧客户端）**：`http://127.0.0.1:18765/sse`，服务端会下发 `/messages?sessionId=...`
- **认证**：请求头 `Authorization: Bearer <访问令牌>`（也支持 `X-WTerm-MCP-Token` 或查询参数 `token`）
- 访问令牌与地址：W Term 主界面 → 设置 → 常规 → **MCP 服务**；弹窗可复制连接信息和打开后台终端列表。
- 仅监听 `127.0.0.1`；保险库锁定、应用退出或 Workspace 销毁后服务自动停止。令牌保存在系统安全存储，读取失败时使用本次运行临时令牌。

## 工具

| 工具 | 功能 |
|---|---|
| `app_status` | 版本、平台、MCP 端口与能力 |
| `list_windows` / `get_active_context` | 当前窗口、活动标签、活动会话与分屏 |
| `list_hosts` / `get_host` | 已保存主机摘要（不含凭据） |
| `list_sessions` | 前台会话与 MCP 后台终端、连接/活动/后台状态 |
| `open_terminal` | 为已保存主机打开交互式 SSH 终端；默认 `background=true` 创建后台 MCP 终端 |
| `read_terminal` | 读取当前窗口活动终端或指定会话（含后台 MCP 终端）；支持 `tail`、`scope=visible`、`redact` |
| `send_terminal` | 向指定交互式终端发送输入（高危命令弹出 W Term 审批） |
| `run_command` | 通过已有 SSH 连接执行非交互命令并返回输出（高危命令审批） |
| `list_background_terminals` | 列出 MCP 创建的后台 AI 终端和尾部输出预览 |
| `bring_terminal_to_front` | 把后台 MCP 终端打开为前台标签并聚焦，同一会话 ID 和连接保持 |
| `close_terminal` | 关闭 MCP 后台终端或已断开会话；前台会话关闭需确认 |
| `list_files` / `read_file` | 远程目录列表与文本文件读取（最大 1 MiB） |
| `list_snippets` | 命令片段列表 |
| `list_processes` / `list_docker_containers` / `get_metrics` | 主机基础监控只读数据 |
| `sync_status` | GitHub 同步状态摘要（不含令牌/恢复码/密钥） |

## 资源

| URI | 内容 |
|---|---|
| `wterm://windows` | 窗口列表与活动会话 |
| `wterm://windows/main/active-terminal` | 当前活动终端内容（支持 `?tail=N&scope=visible&redact=false`） |
| `wterm://sessions` | 会话列表 |
| `wterm://sessions/{sessionId}/terminal` | 指定会话终端内容（含后台 MCP 终端） |
| `wterm://hosts` | 主机摘要 |
| `wterm://background-terminals` | MCP 后台终端列表与预览 |

## 后台 MCP 终端与前台接管

1. 外部 AI 调用 `open_terminal`（默认后台）时，W Term 在后台建立真实 SSH 交互终端，不占用标签页。
2. 顶部会话栏出现 **MCP 后台终端** 按钮（带数量徽标）；弹窗实时显示每个后台终端的客户端、主机、状态与输出预览。
3. 点击 **打开到前台** 会把同一个会话对象加入前台标签并选中，用户可直接输入接管；不会重新连接或新建会话。
4. 前台接管后原会话 ID 不变，MCP 的 `read_terminal` / `send_terminal` / `run_command` / `list_sessions` 仍然有效；`list_sessions` 中该会话变为 `foreground: true`。关闭标签才真正断开并让 MCP 看到会话消失/结束。
5. MCP 客户端断开或重连不会关闭后台会话；后台会话随 W Term 保险库锁定/应用退出而关闭。

## 安全边界

- 不提供主密码、私钥、API Key、代理密码、恢复码或同步令牌读取接口。
- 首次连接未知服务器指纹仍必须在 W Term 界面确认；指纹变化默认阻止。
- 高危命令（删除、停止/重启服务/容器、重定向、管道、sudo 等）必须经过界面审批；前台会话关闭需确认。
- `read_terminal` 默认脱敏可识别凭据，仅显式 `redact=false` 才返回原始缓冲。
