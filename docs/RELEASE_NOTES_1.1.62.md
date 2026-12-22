# W Term 1.1.62 发布说明

W Term 1.1.62（构建 195）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 修复 macOS 更新后无法打开：原因定位为应用内/浏览器下载的更新 DMG 被 macOS 写入 `com.apple.quarantine` 隔离属性，复制替换 `/Applications/W Term.app` 后继承隔离属性；同时 CI 每次构建都生成新的临时自签名证书，Gatekeeper 在替换后提示无法打开并重置证书/钥匙串信任。现在应用内下载的更新 DMG 在打开前会自动移除 `com.apple.quarantine`，并检查 `open` 退出码；本版本 macOS DMG 使用稳定 `W Term Vault Code Signing` 自签名证书，保持 Gatekeeper 与本机钥匙串访问连续性（本机已信任该证书时可正常打开替换后的应用）。
- 稳定签名 CI 支持：Apple release 工作流优先使用 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD` Secrets 导入稳定签名身份，并校验 `scripts/macos-signing-fingerprint.txt` 的 SHA-256 指纹；未配置时回退临时自签名。配置说明见 `docs/MACOS_SIGNING.md`。
- AI / MCP 命令显示：终端窗格右上角新增可折叠的 **AI / MCP 执行记录** 浮层，实时显示来源（AI / MCP）、命令、执行中/完成/失败状态与输出预览；支持隐藏、展开查看最近多条记录以及跳转右侧后台终端查看完整输出。应用内 AI 自动诊断与“后台终端执行”统一标记为 `AI`；外部 MCP 的 `run_command`、`kill_process`、`docker_action`、tmux 操作也通过同一后台记录执行并显示，当前终端与提升到前台的后台 MCP 终端均可见，不向交互式 shell 提示符注入字符。
- 顶部入口精简：移除会话栏右上角的普通后台终端快捷按钮（terminal 图标）；后台终端仍可从右侧栏“后台”面板、AI 面板“打开后台终端”和终端“AI / MCP 执行记录”浮层打开，右上角保留 MCP 后台终端入口用于打开/接管 MCP 后台终端。
- 其余功能与 1.1.61 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容，无数据格式变化。
- macOS 用户建议使用应用内更新（下载并打开 DMG 后替换 App）；若通过浏览器手动下载并仍被 Gatekeeper 提示，可在“隐私与安全性”允许打开，或对 `/Applications/W Term.app` 执行 `xattr -dr com.apple.quarantine`。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 499 项测试与 `flutter analyze` 通过（新增终端 AI/MCP 执行记录浮层测试）。
- 主分支 CI [50986530784](https://github.com/WuBarlynn/W-term/actions/runs/50986530784) 全绿；标签工作流 [50990929899](https://github.com/WuBarlynn/W-term/actions/runs/50990929899) 的 validate/windows/android/linux/apple-release 全部成功，publish 排队期间按回退流程使用本次 CI 构建产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 本地校验并发布。Release 附件包含 macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`；重新下载通过 `shasum -a 256 -c SHA256SUMS.txt` 与 `scripts/verify-release-artifacts.sh 1.1.62 195`，IPA 版本 1.1.62 (195)，APK ABI/版本与固定签名校验通过，两个 macOS App 通过 `codesign --verify --deep --strict` 并签名自本机受信任证书（designated requirement leaf `df8e0619fa950313da156675f69c72e0f54f76a9`）。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。真实 macOS Gatekeeper 更新替换流程、稳定签名证书 Secret 下的标签构建、真实外部 AI 客户端及多窗口交互仍需实机验收。
