# W Term 1.1.35 发布说明

W Term 1.1.35（构建 168）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 新增 AVIF / HEIC / HEIF 内嵌预览：macOS、iOS 使用 ImageIO，Android 使用系统 BitmapFactory（AVIF 需要 Android 12/API 31 及以上），解码后缩放到最长边 4096 并转换为 PNG。
- 终端 Cmd/Ctrl+点击路径与文件面板图片预览都支持这些格式，复用现有图片对话框的缩放、旋转、保存/分享；源图与转换后的 PNG 均限制 50 MB。
- 当前平台无法解码时给出明确提示，用户仍可下载后使用系统应用打开；Windows/Linux 无内置解码器时走该回退。
- 后台解码，不阻塞界面；临时目录在预览关闭后清理。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 410 项测试与 `flutter analyze` 通过，新增平台格式识别、上限与原生通道测试。
- macOS Debug 与 iOS 模拟器本地构建通过；Rust 本轮未改动。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

真实 AVIF/HEIC 样本在 Apple/Android 各系统版本上的方向、色彩、超大图片与解码失败回退仍需真机确认；Windows/Linux 仍不内嵌这些格式。Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 生物识别/应用内安装、双设备 GitHub 同步、弱网与长期日用仍未执行。
