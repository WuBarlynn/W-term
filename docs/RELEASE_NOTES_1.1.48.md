# W Term 1.1.48 发布说明

W Term 1.1.48（构建 181）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 顶部会话栏新增“进入聚焦模式”手动按钮（全屏图标），宽屏与窄屏均可直接点击进入纯终端聚焦模式。
- 聚焦模式右上角退出控件文案明确为“退出聚焦模式”，点击后恢复侧栏与会话栏；F11 快捷键与设置入口保持不变。
- macOS 自动输入法修复：打开“终端自动切英文输入”后，切换到其他应用或主窗口失焦时恢复原输入法；切回 W Term 且终端仍聚焦时重新切到 ASCII；手动切换输入法不会被失焦恢复覆盖。设置说明同步更新；真实输入法行为仍需 macOS 真机确认。
- GitHub 同步设置按平台拆分：macOS、Windows、iOS、Android、Linux 各使用独立设置配置文件（同步记录），不同平台修改设置不再产生跨平台冲突；旧版共享 `app` 设置记录保留并可回退读取，冲突审阅摘要显示平台名称。
- 其余功能与 1.1.47 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 438 项测试与 `flutter analyze` 通过。
- Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。
