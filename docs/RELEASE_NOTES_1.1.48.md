# W Term 1.1.48 发布说明

W Term 1.1.48（构建 181）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 顶部会话栏新增“进入聚焦模式”手动按钮（全屏图标），宽屏与窄屏均可直接点击进入纯终端聚焦模式。
- 聚焦模式右上角退出控件文案明确为“退出聚焦模式”，点击后恢复侧栏与会话栏；F11 快捷键与设置入口保持不变。
- 其余功能与 1.1.47 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 437 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动；主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。
