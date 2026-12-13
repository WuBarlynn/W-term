# W Term 1.1.36 发布说明

W Term 1.1.36（构建 169）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 修复 Windows 隐藏原生标题栏后窗口难以拖动：标签栏空白区域、左侧栏顶部和折叠侧栏顶部现在都可拖动窗口。
- 标签与关闭按钮仍优先响应自身点击；只有空白区域触发窗口拖动，原有 24 px 拖动区保留。
- Windows 最小化/最大化/关闭按钮和窗口状态监听不变。
- Linux 当前没有交付桌面窗口工程；如从源码自行生成 Linux 工程，主窗口保留系统标题栏，拖动由系统处理，不使用本次 Windows 自定义拖动逻辑。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 410 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

Windows 真机拖动、最大化/还原、触控板与多显示器仍需验收；Linux 不在当前四端产物内。Windows 输入与自动更新、Apple 生物识别、iPad 多窗口、Android 生物识别/应用内安装、双设备 GitHub 同步、弱网与长期日用仍未执行。
