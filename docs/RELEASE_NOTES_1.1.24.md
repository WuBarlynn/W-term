# W Term 1.1.24 发布说明

W Term 1.1.24（构建 157）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 文件面板和终端路径预览支持 SVG 内嵌显示，可使用图片预览的缩放、左右旋转、保存/分享；由本机 flutter_svg 解析，不依赖外部服务。
- SVG 单独限制 10 MB，其他图片仍为 50 MB；文件面板与终端路径预览使用同一上限，超限时提示先下载或通过系统应用打开。
- AVIF 仍未内嵌，继续使用系统应用或系统分享；原有 PNG/JPEG/GIF/WebP/BMP 预览保持不变。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 392 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动，最近全量 123 项通过（19 ignored）。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

SVG 在真实设备上的渲染性能、异常/超大文件兼容性和分享落地仍需确认；AVIF 未内嵌。Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行。
