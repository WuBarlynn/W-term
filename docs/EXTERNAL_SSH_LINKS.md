# 外部 SSH 链接协议（堡垒机 / 浏览器）

W Term 桌面端支持从浏览器或堡垒机页面接收外部终端链接，解析连接参数后用一次性凭据连接 SSH 目标。适用于 `ssh://`、Xshell 与 iTerm2 风格的跳转链接。

## 支持格式

### 标准 `ssh://`

```text
ssh://user@bastion.example:2222?name=Prod
ssh://user:password@bastion.example:22?token=otp-9&name=Prod
```

- 主机、端口（1–65535）、用户名、`name`/`title`。
- 凭据可来自 userinfo 密码，或查询参数 `password`/`pass`/`pwd`、`token`/`otp`/`code`。
- 查询参数 `username`/`user`/`login`、`host`、`port`、`name`/`title` 也可用。
- 百分号编码主机、控制字符、非法 `:0` 端口会被拒绝。

### Xshell

```text
xshell://ssh://user:password@host:22?name=Jump
xshell://open?url=ssh%3A%2F%2Fops%40bastion.test%3A2200
xshell://open?target=ssh://...
xshell://open?command=ssh%20ops%40bastion.test%20-p%202202
xshell://...?host=bastion.test&username=ops&port=22
```

解析 `url`/`target`、`c`/`command`、嵌套 `ssh://`、host 查询参数等常见形式。

### iTerm2

```text
iterm2:/command?c=ssh%20ops%40bastion.test%20-p%202202%20-l%20admin
iterm2://ssh://user@bastion.test:22
```

`iterm2:/command?c=...` 只接受 `ssh` 命令，允许 `-p`、`-l`、`-4`、`-6`、`-v`、`-q` 参数；包含 shell 元字符（`; | & \` $ < > ( ) { }`）或未知选项（如 `-o ProxyCommand=...`）会被拒绝。

## 连接流程与凭据

1. 解析链接，校验主机、端口、用户名、密码/Token 字符并清除控制字符。
2. 尝试按 `host + port + username` 匹配已保存主机：
   - 唯一匹配且已保存身份，且链接不含密码/Token：直接使用该已保存身份连接。
   - 其他情况弹出“打开 xxx SSH 链接”对话框：预填用户名与一次性密码/Token，可修改后连接。
3. 连接使用临时会话意图：**不写入主机库、不自动保存密码/Token**；对话框关闭/重定向/连接结束后字符串立即清空，仅存在于内存。
4. 若用户名等与已保存主机一致且密码留空，可使用该主机的已保存身份；未知主机指纹/指纹变化/交互认证仍走 W Term 原生安全对话框。

## 桌面协议注册

- **macOS**：`macos/Runner/Info.plist` 的 `CFBundleURLSchemes` 注册 `wterm`、`ssh`、`xshell`、`iterm2`。
- **Windows**：`installer/wterm.iss` 注册 HKCU `Software\Classes\{wterm,ssh,xshell,iterm2}` URL Protocol；`windows/runner/main.cpp` 启动时调用 app_links 的 `SendAppLinkToInstance()`，已运行实例通过 `WM_COPYDATA` 接收链接并被唤到前台。
- **Linux（Ubuntu）**：`linux/dev.wterm.wterm.desktop` 随包复制为 `wterm.desktop`，`Exec=wterm %u`、`MimeType=x-scheme-handler/{wterm,ssh,xshell,iterm2};`。安装后按包内说明复制到 `~/.local/share/applications`、修正 Exec 为绝对路径并执行 `xdg-mime default` 注册；命令行启动参数也接受这些链接。当前 Linux Runner 使用非单实例启动，浏览器唤起会打开新的 W Term 进程/窗口；Windows 会转发给已运行窗口。
- **iOS / Android**：未注册外部终端协议；`wterm://connect` 既有行为保持不变。

## 限制

- 浏览器对自定义协议的唤起由操作系统和浏览器安全策略控制；W Term 只负责解析并处理收到的链接，不在网页中注入任何脚本。
- 链接中的密码/Token 会经过浏览器、剪贴板或浏览器历史等调用链，可能被记录；优先使用能自动匹配已保存身份的链接或堡垒机一次性 Token。
- 外部链接不会携带或读取本机私钥；如目标需要密钥认证，请先保存对应主机身份。
