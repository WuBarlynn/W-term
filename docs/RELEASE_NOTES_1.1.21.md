# W Term 1.1.21 发布说明

W Term 1.1.21（构建 154）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重要：Android 首次升级需卸载旧版

1.1.20 及更早的 APK 由每次构建临时生成的 debug 密钥签名，无法安全覆盖升级。请先在旧版中导出加密备份，再卸载旧版并安装 1.1.21。1.1.21 起使用固定的发布密钥，之后版本可直接覆盖更新，签名不再变化。

## 重点改进

- Android 快速解锁接入系统 BiometricPrompt，统一支持各厂商指纹、面部识别和虹膜；启用和读取前必须通过系统验证，主密码凭证由 Android Keystore AES-256-GCM 加密保存，关闭快速解锁或凭证失效时一并清除密钥与密文。
- Android 主界面改用 FlutterFragmentActivity，生物识别对话框由系统提供，可保留厂商自己的界面与安全策略；未录入生物识别时仍使用主密码解锁。
- 手机侧栏恢复原生 `Scaffold.drawer`：重新支持滑入/滑出动画、遮罩点击关闭、屏幕边缘滑动和系统返回键；抽屉改为不透明背景与完整宽度，修复 Android 只显示遮罩的问题。
- APK 改用固定发布密钥签名，CI 从 GitHub Actions Secrets 解码密钥，并用 apksigner 校验证书 SHA-256 指纹，防止后续构建意外换签名。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。
- 发布签名密钥不进入仓库；请妥善备份 GitHub Actions Secrets 与本机密钥副本，丢失后无法再为已安装用户提供覆盖升级。

## 验证

- Flutter 全量 389 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动，最近全量 123 项通过（19 ignored）。
- 统一 Build 工作流覆盖四端构建、APK 签名指纹校验与发布附件校验。

## 尚未完成的验收

Android 真机指纹/面部识别、侧栏动画与滑动、覆盖升级、Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 真机 SSH/文件/后台传输、双设备 GitHub 同步、弱网与长期日用仍未执行；自签名 macOS、未签名 iOS、固定密钥 APK 和 Intel 交叉构建不代表相应真机运行验收完成。
