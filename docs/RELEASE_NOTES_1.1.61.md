# W Term 1.1.61 发布说明

W Term 1.1.61（构建 194）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- MCP 危险操作确认改为返回调用方 AI：工具侧不再弹出 W Term 确认对话框；首次调用危险操作返回 `requiresConfirmation` 摘要与一次性 `confirmation_token`（120 秒有效、绑定工具与参数），由调用方 AI 向用户确认后以相同参数附带 `confirmation_token` 重试。覆盖文件写入/删除/重命名/建目录、进程信号、Docker 操作、tmux 管理、端口转发、主机保存/删除、同步执行/冲突/恢复，以及高危 `send_terminal` / `run_command`。
- 无需审批模式：MCP 服务弹窗新增持久化开关“危险操作需要确认”；关闭后危险工具直接执行、不返回确认令牌，适合可信本地自动化；首次主机指纹确认与交互认证仍保留 W Term 原生安全边界。
- MCP 工具扩展：新增 `write_file`、`make_directory`、`rename_path`、`delete_path`、`save_snippet`、`delete_snippet`、`kill_process`、`docker_action`、tmux 会话列表/读取/新建/重命名/结束、端口转发列表/启动/停止、标签/身份/文件夹查询、`save_host` / `delete_host` 与 GitHub 同步执行/历史/冲突/恢复工具；新增 `prompts/list` / `prompts/get` 提示词能力。`write_file` 使用乐观冲突检查并限制 256 KiB；工具描述与 `initialize` 指令同步确认协议。
- 外部 SSH 链接协议：支持浏览器/堡垒机传入 `ssh://`、Xshell（`xshell://`、`xshell://open?url=...`、嵌套 `ssh://`）与 iTerm2（`iterm2:/command?c=ssh ...`、`iterm2://ssh://...`）链接，解析主机、端口、用户名、一次性密码/Token 与名称；安全校验拒绝脚本拼接、未知 ssh 选项、非法端口与控制字符。链接凭据仅保存在内存，不自动写入主机库；优先匹配已保存主机身份，否则弹窗确认后以临时连接建立会话。
- 协议注册：macOS `Info.plist` 注册 `ssh` / `xshell` / `iterm2`；Windows 安装器写入 HKCU URL Protocol，并在 `main.cpp` 使用 app_links `SendAppLinkToInstance()` 将新链接转发给已运行窗口；Linux 包附带 `wterm.desktop` 与注册说明。
- 其余功能与 1.1.60 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容，无数据格式变化；MCP 令牌与确认模式保存在系统安全存储。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 498 项测试与 `flutter analyze` 通过（新增外部 SSH 链接解析与桌面参数测试、MCP 工具/确认令牌单次使用与参数绑定/无需审批模式/stub 测试扩展）；Rust 核心本轮未改动。
- 主分支 CI [50952715658](https://github.com/WuBarlynn/W-term/actions/runs/50952715658) 全绿；标签工作流 [50956570975](https://github.com/WuBarlynn/W-term/actions/runs/50956570975) 的所有构建任务成功，publish 因 macOS runner 容量被取消后按回退流程使用该次构建产物本地校验并发布。Release 附件包含 macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`，重新下载校验 SHA-256、`scripts/verify-release-artifacts.sh 1.1.61 194`、IPA/APK 版本与 APK 签名校验均通过。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。MCP 工具分发/确认令牌/无需审批模式、外部链接解析与后台终端弹窗已由自动化测试覆盖；真实外部 AI 客户端接入、真实 SSH 主机、系统浏览器唤起协议注册与多窗口交互仍需实机验收。
