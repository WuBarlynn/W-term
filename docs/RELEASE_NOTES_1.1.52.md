# W Term 1.1.52 发布说明

W Term 1.1.52（构建 185）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- Windows 回车重连修复：Windows 默认的“硬件键盘输入”模式在终端断开后会丢失键盘焦点监听，导致按回车无效；现在断开状态仍保留焦点监听（只读不插入字符），按 `Enter` 或小键盘 `Enter` 即可直接重连。
- Windows 左下角名称与版本号修复：Windows 原生通道补齐 `buildVersion`，侧栏与锁屏底部恢复显示 `W Term 1.1.52 (185)`。
- macOS 第三方输入法切回修复：App Sandbox 此前阻止访问其他应用的 TSM 本地端口，导致切回第三方输入法时图标已切换但输入法控制器未激活（输入法菜单显示 `…`、无法中文输入）；现在为沙盒放行 `com.apple.tsm.portname` 本地 Mach 端口，通过 TSM 让当前焦点应用完成输入源切换与控制器激活；失败仍回退原有 TIS 逻辑。
- 其余功能与 1.1.51 一致（断线终端回车重连、tmux 鼠标/复制模式与 OSC 52、侧栏文件夹默认收起与全部展开/收起、聚焦退出位置与滚动修复等）。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 446 项测试与 `flutter analyze` 通过；Rust 库测试 128 项通过 / 20 项忽略，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支三端构建通过后再发布标签构建，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`；Windows 硬件键盘模式回车重连与第三方中文输入法切回仍建议在实体设备复核。
