# W Term 1.1.54 发布说明

W Term 1.1.54（构建 187）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- GitHub 同步入口与状态浮窗：同步按钮从顶部会话栏移至左下角设置按钮旁（折叠侧栏与移动抽屉同样保留），按状态显示图标与提示点。点击只打开浮动状态小弹窗，不再直接进入设置界面。
- 浮动状态弹窗：圆角渐变头部显示状态与图标，展示仓库、分支、当前版本、自动/手动同步标识、状态说明与最近操作结果；按状态提供“立即同步 / 恢复并完成同步 / 审阅冲突 / 打开同步设置”及“同步设置 / 版本历史”快捷入口；同步进行中显示进度、禁止误关闭并支持取消。
- 同步设置收拢到设置：主页弹窗只展示状态；完整配置位于 设置 → 同步 → GitHub 同步设置，自动同步开关保留在同一分区。同步设置弹窗重构为状态横幅与分区卡片（仓库与令牌、连接、同步空间、安全与维护、同步操作），保留全部恢复码、轮换、换钥、仅本机范围、冲突与历史功能。
- 同步逻辑：自动同步与手动同步共用单任务，重复点击复用同一次同步，避免并发；手动同步完成或发布失败留下待处理批次时都会刷新主机列表与同步状态；窗口重新聚焦或应用恢复时立即刷新状态；仅在已初始化且无待处理批次时读取冲突列表；托盘与自动同步冲突提醒的“审阅”均打开状态浮窗。
- Linux 桌面版（Ubuntu 24.04 x64 / arm64）随本版本常规发布，并包含相同的同步界面改进。
- 其余功能与 1.1.53 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容；同步协议、恢复码与密钥格式未变。
- 原有仓库配置、恢复码核验与待处理批次无需重新配置；自动同步开关仍保留在本机。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz（解压运行 `./wterm`，运行时依赖 `libgtk-3-0 libsecret-1-0 libayatana-appindicator3-1 libssl3 gnome-keyring`）。

## 验证

- Flutter 全量 459 项测试与 `flutter analyze` 通过（新增同步状态浮窗、同步任务/取消、窄屏布局、历史恢复与入口位置测试）；Rust 核心本轮未改动。
- 主分支 CI `50636272446` 与标签工作流 `50638762552` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`，重新下载后 SHA-256 全部通过，IPA 版本为 1.1.54 (187)，APK 含 classes.dex 与三 ABI Rust 核心库，Linux 两架构 ELF/版本字符串核对通过。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。新的同步状态浮窗与单任务逻辑已由 Flutter 自动化测试覆盖，但真实 GitHub 双设备同步与各平台实际操作手感仍需实机验收。
