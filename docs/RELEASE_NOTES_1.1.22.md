# W Term 1.1.22 发布说明

W Term 1.1.22（构建 155）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- Android 支持应用内检查、下载和安装 APK 更新：沿用 GitHub Release 与 SHA256SUMS 校验，原生安装前再次核对包名和版本，并通过 FileProvider 交给系统安装器。首次使用需允许 W Term 安装未知应用，应用会直接打开对应系统设置页。
- Android 1.1.21 起已使用固定发布签名，更新 APK 可以直接覆盖安装，不再需要卸载。iOS 仍通过签名渠道重新安装，不显示应用内更新入口。
- Android 解锁后的保险库增加应用切换隐私遮罩：切到后台时覆盖主机、终端和对话内容，返回前台后恢复；系统生物识别面板期间不会误触发。
- 沿用 Android 指纹/面部识别快速解锁与固定签名 APK，六项发布附件和校验文件保持不变。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起可直接覆盖升级；仍在使用 1.1.20 或更早版本的用户需先导出备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 390 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动，最近全量 123 项通过（19 ignored）。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

Android 应用内安装、未知来源授权、真实覆盖升级与后台隐私遮罩仍需真机确认；Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行。
