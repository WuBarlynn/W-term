# W Term 1.1.49 发布说明

W Term 1.1.49（构建 182）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- macOS 自动输入法恢复修复：系统切换到其他应用后会再次套用目标应用记住的输入源，覆盖过早的恢复；现在失焦恢复后会在切换完成后短暂复核并重新恢复原输入法，同时仍保留终端聚焦期间的手动输入法选择，切回 W Term 时重新切到 ASCII。
- Windows 新增“终端自动切英文输入”：聚焦终端时切换到英文键盘布局（优先使用已安装的英文布局，默认美式英语），离开终端或切换到其他应用时恢复原输入法；终端聚焦期间手动切换的布局不会被失焦恢复覆盖。设置入口与 macOS 共用同一开关。
- 其余功能与 1.1.48 一致（手动聚焦模式按钮、按平台独立的 GitHub 同步设置等）。

## 平台说明与兼容性

- macOS 使用 Carbon TIS 切换与恢复输入源；Windows 使用 Win32 键盘布局与输入法切换，无需额外系统权限。
- Windows 真机输入法/布局切换与恢复仍需在实体 Windows 设备上确认；macOS 已在本机开发环境验证失焦恢复，仍建议在常用输入法上复核。
- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 439 项测试与 `flutter analyze` 通过（含新增的 macOS/Windows 输入法设置显示测试）。
- Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；macOS 本地 debug 构建与主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。
