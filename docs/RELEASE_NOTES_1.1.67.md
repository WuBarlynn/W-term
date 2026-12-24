# W Term 1.1.67 发布说明

W Term 1.1.67（构建 200）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 本轮修复

- **AI 对话按主机绑定**：每个对话记录新增 `host` 绑定与 `hostName` 显示名。AI 面板、历史列表、自动选中、新建、删除与导入都只针对当前主机的对话；切换到另一个窗格时立即换用该主机的对话，不再共用“公共对话”。
- **旧对话迁移**：升级前没有主机字段的对话，会在首次被某个主机打开时自动归属到该主机并回写；之后只在该主机显示。
- **界面提示**：AI 面板标题显示当前主机（如 `root@aliyun`），历史弹窗标题显示 `历史对话 · <主机>`。
- **存储与同步**：对话 JSON、GitHub 同步的 8 个 `ai-history-*` 分片与导出/导入均保留主机绑定；Rust 侧校验绑定字段长度与非法字符，旧版数据继续兼容。
- **切换安全**：切换主机时取消正在进行的 AI 请求并清空当前会话，避免把上一个主机的上下文或回复写入新主机。

## 兼容性与升级

- 无破坏性数据变化：旧对话、同步快照与导出文件可直接读取；已有主机/身份/设置/布局不受影响。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 **527 项**测试与 `flutter analyze` 通过，新增主机隔离、旧对话迁移、编码/同步分片绑定字段与历史弹窗主机标题用例。
- Rust 全量测试通过（含对话绑定字段校验），`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支 CI [51515924566](https://github.com/WuBarlynn/W-term/actions/runs/51515924566) 全绿（`efead81`）；标签工作流 [51519387745](https://github.com/WuBarlynn/W-term/actions/runs/51519387745) 全部成功并由 CI 自动发布。由于仓库未配置 macOS 签名 Secret，CI 回退临时证书；发布后将两个 DMG 替换为本机 `W Term Vault Code Signing` 稳定签名版本，并重新生成了 SHA256SUMS。
- Release 共 9 个附件。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 1.1.67 (200)；APK 含 classes.dex 与三个 ABI 的 `libapp.so`/`libwterm_core.so`；Linux 双架构含 `wterm.desktop` 与版本串；DMG 版本 1.1.67 (200)、架构正确，`codesign --verify --deep --strict` 通过，leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。
- 后续发布前需在仓库 Secrets 配置 `MACOS_SIGNING_CERT_P12` 与 `MACOS_SIGNING_CERT_PASSWORD`，避免 CI 自动发布再次使用临时证书。

## 尚未完成的验收

D3 真机验收矩阵仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md`。真实输入法、键盘起落、安全区内实际列行数、横屏带键盘高度与平板/桌面宽度边界仍需真机确认。
