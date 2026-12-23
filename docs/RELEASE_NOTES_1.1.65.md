# W Term 1.1.65 发布说明

W Term 1.1.65（构建 198）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 本轮改进

- 手机第二行工具栏按 1.1.63 复核建议落实尺寸与分隔：横屏第一行 38、第二行 44（开启紧凑标签时第一行保持 30），竖屏第二行同样 44；终端与两行工具栏之间增加一条低对比分隔线，减少大面积高亮与嵌套底色。
- 手机第二行的文件、侧栏、广播、更多与聚焦退出按钮放大到 36–38 逻辑像素的触控区，横屏快捷键仍保持 44×32；不改变发送、失效与焦点逻辑。
- 标签拖动图标视觉权重降低（12 号、55% 不透明度、固定 18×32 命中区），拖动排序手势与工具提示保持不变。
- 新增 10 次聚焦/右栏开关循环回归：同一窗格实例、同一撰写草稿、仅一个终端视图，无重复监听、无多余输出、无重连。

## 兼容性与升级

- 无数据格式、设置项或协议变化；主机、身份、布局、保险库、同步、AI 配置与历史保持兼容。
- 终端字号、行高、字体与系统缩放沿用用户现有设置；本轮只调整手机工具栏尺寸、分隔与触控区。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 **512 项**测试与 `flutter analyze` 通过（新增 10 次聚焦/面板循环回归；1.1.64 的状态保持、抽屉、边距、快捷键与面板开关用例继续通过）。
- Rust 核心本轮未改动，继续使用基线 **132 passed / 20 ignored**；`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支 CI [51319919189](https://github.com/WuBarlynn/W-term/actions/runs/51319919189) 全绿（`ea2c371`）。
- 标签工作流 [51333419958](https://github.com/WuBarlynn/W-term/actions/runs/51333419958) 的 validate、windows、android、linux x64/arm64 成功；apple-release 连续三次在排队阶段因 macOS runner 容量被取消，未执行任何步骤。iOS 未签名 IPA 改用本机同一 `scripts/package-ios-unsigned.sh` 从 `ea2c371` 构建（1.1.65 / 198 / arm64），与本次 run 的 Windows、Android、Linux 产物及本机稳定证书签名的 macOS arm64/Intel DMG 一起通过 `scripts/verify-release-artifacts.sh 1.1.65 198` 后发布。
- Release 共 9 个附件。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 版本 1.1.65 (198)、arm64；APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`；Linux x64/arm64 均含 `wterm.desktop` 与版本串；两个 macOS DMG 内 App 版本 1.1.65 (198)、架构正确，通过 `codesign --verify --deep --strict`，designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 尚未完成的验收

D3 真机验收矩阵仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md`。真实输入法、键盘起落、安全区内实际列行数、横屏带键盘高度与平板/桌面宽度边界仍需真机确认。
