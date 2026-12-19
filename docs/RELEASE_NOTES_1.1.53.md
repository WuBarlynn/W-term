# W Term 1.1.53 发布说明

W Term 1.1.53（构建 186）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 侧栏文件夹状态保持：收起侧栏再展开、或切换“身份 / 密钥”后，不再把文件夹重置为全部收起；仅在本次启动首次加载时默认全部收起，之后保留手动展开/收起和“全部展开/收起”的结果。
- 修复软换行复制：xterm 在 shell/readline 重绘使用行内清除（`\r\x1b[K` 等）时不再清除软换行标记，分屏或窄窗口下一条被视觉折行的命令复制时不再在中间插入换行或被截断。
- 移除本地终端入口：删除主页“本地终端”按钮、设置页入口、托盘菜单项、`local-terminal` 快捷键及默认绑定（该入口点击后无法连接，用户确认不需要）。
- Linux 桌面版补充（同版本 1.1.53 / 186，无新增功能）：新增 Ubuntu 24.04 x64 / arm64 的 Flutter GTK 桌面工程与独立 `Linux` 工作流，对齐现有桌面能力（多标签 / 分屏、SSH / SFTP、tmux 鼠标与 OSC 52、断线回车重连、托盘与系统通知、独立终端窗口、系统更新检查、GitHub 同步、文件 / 命令补全、剪贴板图片、`xdg-open` 打开文件、版本显示与 `wterm://connect` 启动参数）。Linux 保留系统标题栏、使用系统输入法，不提供自动切英文与全局显示快捷键。
- 其余功能与 1.1.52 一致（Windows 回车重连与左下角版本号、macOS TSM 第三方输入法激活、tmux 鼠标/复制模式与 OSC 52、聚焦退出位置等）。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- 文件夹默认收起只在首次加载时生效，不修改主机归属。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。
- Linux：`wterm-linux-1.1.53-186-x64.tar.gz`、`wterm-linux-1.1.53-186-arm64.tar.gz`（Ubuntu 24.04；解压后运行 `./wterm`；运行时依赖 `libgtk-3-0 libsecret-1-0 libayatana-appindicator3-1 libssl3 gnome-keyring`）。Linux 作为附加产物追加到同一 `v1.1.53` Release，其他平台已有附件与校验值保持原样。

## 验证

- Flutter 全量 451 项测试与 `flutter analyze` 通过；Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支 CI 的 Windows / Android / Linux x64 / Linux arm64 构建通过；Linux 专用工作流仅构建 Linux，重新构建 x64 / arm64 并通过发布校验。
- Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`；重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过；arm64 Linux 包在 Ubuntu 24.04 arm64 容器通过 Xvfb 启动冒烟。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。Ubuntu 桌面实际交互（输入法、托盘、窗口管理器、声音/通知等）仍需实机验收。
