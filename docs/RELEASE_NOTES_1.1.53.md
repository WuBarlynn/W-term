# W Term 1.1.53 发布说明

W Term 1.1.53（构建 186）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 侧栏文件夹状态保持：收起侧栏再展开、或切换“身份 / 密钥”后，不再把文件夹重置为全部收起；仅在本次启动首次加载时默认全部收起，之后保留手动展开/收起和“全部展开/收起”的结果。
- 修复软换行复制：xterm 在 shell/readline 重绘使用行内清除（`\r\x1b[K` 等）时不再清除软换行标记，分屏或窄窗口下一条被视觉折行的命令复制时不再在中间插入换行或被截断。
- 移除本地终端入口：删除主页“本地终端”按钮、设置页入口、托盘菜单项、`local-terminal` 快捷键及默认绑定（该入口点击后无法连接，用户确认不需要）。
- 其余功能与 1.1.52 一致（Windows 回车重连与左下角版本号、macOS TSM 第三方输入法激活、tmux 鼠标/复制模式与 OSC 52、聚焦退出位置等）。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- 文件夹默认收起只在首次加载时生效，不修改主机归属。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 449 项测试与 `flutter analyze` 通过；Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。
