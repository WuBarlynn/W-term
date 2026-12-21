# W Term 1.1.58 发布说明

W Term 1.1.58（构建 191）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 顶部栏空白修复：移除 Windows 自定义标题栏前的 24 px 空白拖动占位，并统一收紧顶部聚焦、新建与后台终端等图标按钮尺寸（32 px）；检查 macOS / Windows / Linux / 移动端会话栏，移除旧同步按钮位置及重复 AI 按钮留下的空间，只保留终端工具栏 AI 入口与右侧栏 AI 标签。
- AI 回复 Markdown：AI 回答改为 Markdown 渲染（标题、列表、粗体、代码块、引用、链接），支持选中复制，http/https 链接使用系统浏览器打开；用户消息仍保持纯文本气泡。
- AI 配置跨平台共享同步：AI 环境与 API Token 从各平台独立设置中拆出为共享 `ai` 设置记录，修改后会在 GitHub 加密同步空间内同步到所有平台；保留旧客户端兼容信封，旧版本设备可继续同步且不会丢失该记录；新设备使用默认 AI 配置时不会用空配置覆盖已有共享配置。
- AI 历史对话：新增新对话、历史对话列表、切换、删除与清空当前对话；发送、回复完成、取消、删除后自动保存当前对话（流式输出期间不逐字写库）；历史保存在 SQLCipher 保险库的 `conversations` 记录中，Rust 端校验会话数量、角色、字段与体积上限。
- 历史同步与性能：AI 对话历史按会话 ID 稳定哈希分片到 8 个同步设置记录（`ai-history-0..7`），每条记录带完整兼容信封，可按分片合并与解决冲突，避免修改一个对话就与整份历史冲突；总历史限制约 2 MiB、最多 80 个会话、每会话最多 200 条消息，超长消息按 UTF-8 字节安全截断，保证同步快照与设置文档不膨胀。说明：本地不是纯明文 JSON 而是 SQLCipher 数据库；远端仍是一个 AES-GCM 加密快照包（内含按记录三方合并、未变化时不发布），本次通过分片与容量上限降低大历史对加解密、上传和冲突范围的影响，同时保持原子发布、历史版本恢复与旧客户端兼容。
- 历史导出/导入：历史对话窗口提供导出与导入；桌面端使用保存对话框，移动端使用系统分享，导入按会话 ID 合并并保留更新时间较新的版本；导出格式为带版本号的 UTF-8 JSON，便于迁移与备份。
- 其他：AI 设置中的同步说明更新为“跨平台端到端加密共享”，删除 AI 环境提示改为跨平台同步语义；同步冲突审阅中区分“共享 AI 配置”与“AI 对话历史”。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据与既有 AI 配置保持兼容；旧版本客户端会原样保留新增的共享 AI/历史记录。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 487 项测试与 `flutter analyze` 通过（新增 AI 历史编解码/分片/容量裁剪/导入合并、共享 AI 配置与平台设置合并、Markdown 渲染与历史列表/切换/删除测试）；Rust 库测试 **130 通过 / 20 忽略**，`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过（新增 SQLCipher 对话记录校验与共享 AI/历史同步信封测试）。
- 主分支 CI `50739924055` 与标签工作流 `50743444205` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.58 191` 通过，IPA 版本 1.1.58 (191)，APK 含 classes.dex 与 arm64-v8a / armeabi-v7a / x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle / ELF / 版本字符串核对通过。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。顶部栏布局、AI Markdown/历史交互、导出/导入与跨平台设置同步已由自动化测试覆盖，但 Windows/各平台真实窗口布局、真实模型接口与真实双设备 GitHub 同步仍需实机验收。
