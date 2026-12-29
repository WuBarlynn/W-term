# `wterm://` 深链接用法

`wterm://` 是 W Term 的私有 URL Scheme，用于从浏览器、脚本、快捷指令或其他应用**打开一个新的连接表单并预填主机信息**。它不会自动连接、不会执行命令，也不接受密码或私钥。

外部终端链接（`ssh://`、Xshell、iTerm2）请见 [EXTERNAL_SSH_LINKS.md](EXTERNAL_SSH_LINKS.md)。

---

## 1. 语法

```text
wterm://connect?host=<主机>&port=<端口>&username=<用户名>&name=<显示名称>
```

也接受 `wterm:///connect?...` 形式（`connect` 写在路径中）。Scheme 与作为主机名的 `connect` 不区分大小写；路径形式需写成小写 `/connect`。

| 参数 | 必填 | 说明 | 限制 |
|---|---|---|---|
| `host` | 是 | 主机名或 IP | 1–255 字符；不能包含空白、控制字符、`%` |
| `port` | 否 | SSH 端口，默认 `22` | 1–65535；`port=` 为空会被忽略整条链接 |
| `username` | 否 | 登录用户名 | ≤128 字符；不能包含控制字符 |
| `name` | 否 | 主机列表/标签显示名称 | ≤128 字符，超出截断；为空时使用 `host` |

不支持的查询参数会被忽略。密码、Token、私钥等凭据**不会**从 URL 读取。

---

## 2. 示例

```text
wterm://connect?host=example.com
wterm://connect?host=example.com&port=2222
wterm://connect?host=10.0.0.8&port=22&username=ops&name=Prod%20Bastion
wterm:///connect?host=example.com&username=alice
```

网页中：

```html
<a href="wterm://connect?host=bastion.example.com&username=ops">在 W Term 中打开</a>
```

命令行唤起：

```bash
# macOS
open "wterm://connect?host=example.com&username=ops"

# Windows（cmd / PowerShell）
start "" "wterm://connect?host=example.com&username=ops"
Start-Process "wterm://connect?host=example.com&username=ops"

# Linux
xdg-open "wterm://connect?host=example.com&username=ops"
wterm "wterm://connect?host=example.com&username=ops"
```

iOS 可在 Safari 地址栏输入，或用“快捷指令”的“打开 URL”动作；macOS 也可直接粘贴到 Safari。

---

## 3. 打开后的行为

1. **预填连接表单**：有身份管理的桌面保险库会打开“添加主机”编辑器，并预填主机、端口、用户名与名称；其他情况打开普通连接对话框。
2. **保存属于新建**：链接生成的记录按新建语义保存，不会因为 ID 不在库中而被当成“已删除主机”。第一次保存成功后，代理绑定重试才会复用该记录。
3. **取消零写入**：关闭表单不会创建主机、身份或最近记录。
4. **不会自动连接**：仍需用户确认凭据并点击连接/保存。
5. **同一时间只处理一个连接**：已有连接正在进行时，会提示“已有连接正在进行，请稍后重试深链接。”，链接被忽略。

无效链接（缺少 `host`、端口越界、主机含空白/控制字符/`%`、`port=` 为空等）会被静默忽略，不会弹出错误对话框。

---

## 4. 各平台注册情况

| 平台 | 注册情况 | 说明 |
|---|---|---|
| macOS | 已注册 | `Info.plist` 的 `CFBundleURLSchemes` 含 `wterm`（同时注册 `ssh`/`xshell`/`iterm2`） |
| iOS / iPadOS | 已注册 | `Info.plist` 仅注册 `wterm`；由系统交给已运行的 App |
| Windows | 安装版已注册 | 安装器写入 HKCU `Software\Classes\wterm` 的 URL Protocol；新链接通过 `WM_COPYDATA` 转发给已运行窗口并唤到前台 |
| Windows 便携版 | 未注册 | ZIP 版不解压安装，不会写注册表；需使用安装版或手动按 `wterm://` 命令行参数启动 |
| Linux（Ubuntu） | 包内提供 | `wterm.desktop` 声明 `MimeType=x-scheme-handler/wterm;` 与 `Exec=wterm %u`；安装后执行 `xdg-mime default wterm.desktop x-scheme-handler/wterm`。当前为非单实例，浏览器唤起会打开新进程/窗口 |
| Android | 未注册 | `AndroidManifest.xml` 没有 `wterm` 的 VIEW intent-filter；需通过应用内入口连接 |

Windows 安装器注册示例（HKCU，无需管理员权限）：

```text
HKCU\Software\Classes\wterm
  (Default) = "URL:wterm Protocol"
  "URL Protocol" = ""
HKCU\Software\Classes\wterm\shell\open\command
  (Default) = "<安装目录>\wterm.exe" "%1"
```

---

## 5. 安全说明

- `wterm://` 只承载主机元数据，**不接受密码、Token 或私钥**；链接可以被浏览器历史、聊天记录或网页日志留存，因此不要把凭据拼进 URL。
- 链接不会自动连接，也不会自动保存，必须由用户在表单中确认。
- 已删除的主机不会因旧链接“复活”：链接按新建记录处理，已有记录的编辑仍走三方合并校验。
- 需要一次性密码/堡垒机 Token 的场景，请使用 `ssh://` 外部链接（凭据仅保存在内存中），或先在本机保存身份后再用 `wterm://` 预填。

---

## 6. 故障排查

| 现象 | 可能原因 | 处理 |
|---|---|---|
| 点击链接无反应 | 协议未注册（便携版、Linux 未执行 `xdg-mime`、浏览器拦截自定义协议） | 使用安装版；Linux 执行 `xdg-mime default`；在浏览器中改为手动确认打开 |
| 打开后没有表单 | `host` 缺失/非法、端口为 0 或越界、`connect` 拼写错误 | 核对 `host`、`port` 与路径；端口留空时删除 `port` 参数 |
| 提示已有连接正在进行 | 当前正在连接其他主机 | 等待当前连接结束后重试 |
| 保存后找不到主机 | 表单被取消或保存失败 | 取消不会写入；保存失败会保留表单并提示原因 |
| Windows 只打开新窗口 | 使用了便携版或旧版本 | 安装新版安装包；已运行实例会收到转发链接 |

---

## 7. 与外部 SSH 链接的区别

| | `wterm://connect` | `ssh://` / `xshell://` / `iterm2:` |
|---|---|---|
| 用途 | 预填一个新的 W Term 连接 | 从堡垒机/外部终端跳转连接 |
| 凭据 | 不接受 | 可携带一次性密码/Token（仅内存） |
| 保存 | 用户确认后可保存为新主机 | 临时会话，不写入主机库 |
| 平台 | macOS/iOS/Windows 安装版/Linux | macOS/Windows/Linux（iOS/Android 未注册） |
