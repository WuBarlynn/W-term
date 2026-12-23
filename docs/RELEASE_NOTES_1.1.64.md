# W Term 1.1.64 发布说明

W Term 1.1.64（构建 197）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

### 手机排版与状态保持

- 聚焦模式、右侧栏开关、横竖屏旋转不再重建终端窗格：撰写栏草稿、输入焦点、选区、历史回滚位置与光标保持；面板全屏覆盖时终端主动退出焦点，键盘输入不会进入被遮挡的 shell。
- 横屏手机改为使用现有主机抽屉，不再常驻 256 宽主机树或 48 宽窄栏；右侧栏在手机上始终覆盖显示，不参与并排分栏；平板的宽布局与桌面阈值保持不变。
- 第二行工具栏在手机上统一承载连接状态、文件、侧栏、广播、停止与更多菜单；横屏把 `Esc / Tab / Ctrl-C / Ctrl-D / Ctrl-L / 方向键` 移入第二行中段，竖屏保留 46 高底部快捷键栏；脱离聚焦模式改为第二行图标，不再用长按钮遮挡首行。
- 手机终端四边留白由 12 降为 6（底部仍叠加用户自定义底部留白），桌面保持 12；AI / MCP 执行记录在手机上收进第二行，展开为受窗口约束、内部滚动的内容，不再常驻覆盖终端文字。

### 数据与输入安全

- 广播确认：弹窗前冻结会话 ID 与实际连接实例，确认期间新增、替换、重连或断开会中止本次开启并提示重新确认，未确认的会话不会收到输入。
- macOS 单容器存储：容器存在但版本未知或内容损坏时只读并保留原始字节，写入与批量删除明确失败，不再用空表覆盖；写入先克隆、成功后才替换缓存，失败值不会在后续启动中复活；删除保留墓碑。
- `wterm://connect` 深链接只作为“新建连接预填”，不再被已删除主机保护误判；取消不写入任何主机。
- 主机编辑改为事务内三方合并：本表单未修改的字段保留其他窗口/同步的最新值，双方修改同一字段或记录已删除时整体回滚（含同事务内的新身份）；代理绑定失败后重试复用已保存主机 ID，不再重复创建主机或身份。
- 新建空文件夹改为对最新列表原子追加：其他窗口新增的空目录不会被旧列表覆盖，重名不会重复创建。
- MCP `read_file` 改由原生有界读取：元数据超限直接拒绝，读取最多“上限 + 1 字节”兜底，并校验读取期间文件未变化，不再先把整个文件下载到临时目录；MCP `open_terminal` 等待超时只终止本次连接尝试，迟到的确认不会创建多余会话。

### 右侧栏与开关

- 工具栏 AI / 监控 / tmux / 文件按钮改为按状态切换：同一会话同一面板再次点击才关闭；从 A 切到 B 时激活 B 并保持面板打开；菜单项仍保持“请求打开”的幂等语义。桌面并排面板打开时终端保持可见与可聚焦。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容；无存储格式变更。
- 已保存的终端字号、行高、字重、字体与系统缩放保持不变；本轮只调整手机边距与工具栏布局。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 **511 项**测试与 `flutter analyze` 通过；新增 `test/state_retention_test.dart`（聚焦/旋转保持草稿与窗格实例、横屏抽屉、手机边距、横屏快捷键、文件面板开关）、`test/handoff_scope_test.dart` 的广播确认快照与深链接预填回归、`test/secure_store_test.dart` 的未知版本/损坏容器/写入失败回归。
- Rust 库测试 **132 passed / 20 ignored**（新增主机编辑三方合并与文件夹原子追加用例），`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过。
- 主分支 CI [51297305129](https://github.com/WuBarlynn/W-term/actions/runs/51297305129) 全绿；标签工作流 [51303798446](https://github.com/WuBarlynn/W-term/actions/runs/51303798446) 的 validate/windows/android/linux x64/arm64 成功，apple-release 首次因 macOS runner 容量取消、重跑后成功，publish 排队期间取消自动发布，按回退流程使用本次 CI 的 iOS IPA/Windows/Android/Linux 产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 本地组装发布。
- Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，IPA 版本 1.1.64 (197)，APK 含 `classes.dex` 与三个 ABI 的 `libapp.so`/`libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构含 `wterm.desktop` 与版本串，两个 macOS App 通过 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 尚未完成的验收

D3 真机验收矩阵仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md`。手机端真实输入法（iOS 第三方键盘、Android 中文候选）、键盘起落各 10 次、安全区内实际列行数、横屏带键盘高度、平板与桌面 759/760、849/850、899/900 边界仍需真机确认；macOS 钥匙串单容器异常分支与升级迁移也需实机复核。
