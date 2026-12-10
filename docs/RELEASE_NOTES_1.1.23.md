# W Term 1.1.23 发布说明

W Term 1.1.23（构建 156）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 修复 Android 文件导出：单文件下载、批量文件下载、ZMODEM 接收、加密保险库备份和加密私钥导出不再调用 Android 未实现的保存对话框，统一交给系统分享/保存面板。
- Android 多选下载可一次分享多个文件；选择中包含文件夹时会明确提示移动端暂不支持批量文件夹分享，避免写入无权限的目录。
- iOS 保持系统分享面板，macOS/Windows/Linux 保持原生保存对话框；桌面端后台下载、进度和停止逻辑不受影响。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 392 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动，最近全量 123 项通过（19 ignored）。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

Android 分享面板、批量文件夹导出与上传目录选择仍需真机确认；Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行。
