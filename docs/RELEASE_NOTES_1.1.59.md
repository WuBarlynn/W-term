# W Term 1.1.59 发布说明

W Term 1.1.59（构建 192）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点修复

- 检查更新 403 修复：此前检查更新直接请求匿名 GitHub REST API（`/repos/.../releases/latest`），同一出口 IP 很快触发 GitHub 60 次/小时限流并返回 HTTP 403。现在 API 返回 403/429 或其他错误时自动回退到不占 REST 配额的 GitHub 发布 Atom 源（`releases.atom`）解析最新版本与更新说明，并从发布附件 HTML 片段（`expanded_assets/<tag>`）解析各平台安装包及校验文件链接；任何平台（macOS / Windows / Linux / Android）检查更新都使用同一回退通道。
- 限流状态记忆：API 触发 403/429 后在本次运行内暂停 30 分钟直接走发布页通道，避免反复请求被限流接口；API 成功且当前已是最新版本时不再额外请求发布页。
- 下载链路保持：回退得到的附件链接仍指向 GitHub Release 下载地址，继续走原有的重定向下载、SHA256SUMS 校验、桌面端安装包与 Android APK 更新流程；发布附件页不可用时仍会提示新版本并允许打开 GitHub 发布页手动下载。
- 错误提示改进：API 与备用通道同时失败时给出合并的可读错误，不再只显示“服务器返回 403”。
- 其余功能与 1.1.58 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容，无数据格式变化。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 489 项测试与 `flutter analyze` 通过（新增发布 Atom 解析、附件 HTML 解析、模拟 API 403 自动回退及 30 分钟限流跳过的本地 HTTP 测试）；Rust 核心本轮未改动。
- 主分支 CI `50763975010` 与标签工作流 `50768398167` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.59 192` 通过，IPA 版本 1.1.59 (192)，APK 含 classes.dex 与 arm64-v8a / armeabi-v7a / x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle / ELF / 版本字符串核对通过。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。更新检查回退已由本地模拟 HTTP 测试和公开 GitHub 发布页端点核对，但各平台真实网络（代理、企业防火墙、GitHub 限流）下的升级流程仍需实机验收。
