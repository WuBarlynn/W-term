# W Term 1.1.20 发布说明

W Term 1.1.20（构建 153）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- macOS 红色关闭按钮改走统一的关闭确认通道：原生按钮与 `performClose` 通过 `dev.wterm/window` 请求 Dart 处理，不再触发无标题窗口的系统提示音；有会话时窗口保持可见并等待确认，无会话时直接退出。
- Android/iOS 竖屏侧栏重做为覆盖面板：左侧实体面板加右侧遮罩，点击遮罩、系统返回或面板关闭按钮都能收起；选择主机、打开设置等操作会先收起侧栏并立即继续，不再依赖 `Scaffold.drawer` 或固定延迟。
- 横屏、平板与桌面侧栏保持可滚动、可折叠与可调宽；手机端文件夹和主机拖拽仍禁用，避免误触。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为调试签名通用 APK。

## 验证

- Flutter 全量 388 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动，最近全量 123 项通过（19 ignored）。
- macOS Release 本机构建通过；统一 Build 工作流覆盖 macOS、Windows、Android、iOS 与发布附件校验。

## 尚未完成的验收

macOS 红色按钮真实点击、Android 真机竖屏侧栏、Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行；自签名 macOS、未签名 iOS、调试签名 APK 和 Intel 交叉构建不代表相应真机运行验收完成。
