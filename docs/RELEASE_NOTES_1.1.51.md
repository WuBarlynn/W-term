# W Term 1.1.51 发布说明

W Term 1.1.51（构建 184）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 断线终端回车重连：终端断开后，只要该窗格获得焦点，按 `Enter` 或小键盘 `Enter` 即可直接重新连接，无需再点工具栏刷新按钮或打开窗格菜单。带 Cmd / Ctrl / Alt / Shift 修饰键的回车不会触发，避免误操作。
- 工具栏“重新连接”提示更新为“重新连接（回车）”，原按钮与窗格菜单入口保持不变；本地终端、临时连接等无法自动重连的场景继续显示原有提示。
- 其余功能与 1.1.50 一致（tmux 鼠标/复制模式与 OSC 52、macOS TSM 输入法激活、侧栏默认收起与全部展开/收起、聚焦退出位置与滚动修复等）。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 445 项测试与 `flutter analyze` 通过；Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。
