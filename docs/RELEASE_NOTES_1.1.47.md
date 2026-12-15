# W Term 1.1.47 发布说明

W Term 1.1.47（构建 180）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 保存连接入口：在可保存凭据的连接表单中输入密码或私钥后，主按钮明确显示“保存并连接”，并说明凭据在连接前写入本机、即使连接失败已保存配置仍保留、可在主机列表删除；密码清空切换为临时交互连接时按钮恢复“连接”。临时连接入口仍保证不保存主机与凭据。
- 临时目录清理保护：启动清理现在检查匹配目录及其子文件的最新修改时间，避免仍在写入的 `wterm-upload-*` 等长任务目录因目录自身时间较旧而被清理。
- 其余功能与 1.1.46 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 436 项测试与 `flutter analyze` 通过。
- Rust 库测试 127 项通过 / 20 项忽略，`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过。
- 主分支三端构建通过后再发布标签构建；Android CI 校验固定签名指纹，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行：macOS/Windows/iOS/Android 真机输入、窗口、生物识别、系统授权、后台与更新；双设备 GitHub 同步弱网恢复；真实设备覆盖升级与至少四周日用记录。
