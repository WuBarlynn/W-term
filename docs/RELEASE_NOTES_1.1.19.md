# W Term 1.1.19 发布说明

W Term 1.1.19（构建 152）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 上传、批量下载和桌面单文件下载可以停止当前正在传输的文件；Rust 核心在分块边界中止并清理临时文件，剩余等待项同时取消。
- 标签栏全局传输入口新增停止按钮，上传/下载任务对话框也可停止当前传输。
- 后台上传在文件面板关闭后继续处理无冲突文件；同名冲突通过应用根窗口确认，完成摘要不再依赖原文件面板。
- macOS 红色关闭按钮修复：关闭确认显示期间窗口保持可见，确认后应用退出。
- iOS/Android 禁用文件夹和主机拖拽，避免误触；桌面平台保留拖拽整理。
- 左侧主机栏图标改为软底图标块，图标与文字间距、垂直对齐和标题层级重新调整，行高不变。
- 新增 Android Release APK 构建与发布附件。

## Android 说明

- APK 使用调试签名，仅用于直接安装测试，不可直接上架应用商店。
- SSH/SFTP、终端、保险库、同步和文件预览共用 Flutter + Rust 核心；移动端仍禁用桌面窗口、托盘和文件夹拖拽。

## 兼容性与升级

- 主机、文件夹、标签和现有布局配置保持兼容。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为通用 APK。

## 验证

- Flutter 全量 388 项测试与 `flutter analyze` 通过。
- Rust 全量 123 项通过（19 ignored）。
- Android APK 由统一 Build 工作流使用 Java 17、NDK 27.3、四个 Android Rust target、vendored OpenSSL 和 core library desugaring 构建；APK 结构纳入发布校验。

## 尚未完成的验收

真实 Windows 输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行；自签名 macOS、未签名 iOS、调试签名 APK 和 Intel 交叉构建不代表相应真机运行验收完成。
