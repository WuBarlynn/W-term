# W Term 1.1.55 发布说明

W Term 1.1.55（构建 188）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 同步浮窗贴紧定位：桌面端弹窗按左下角同步按钮的实际位置锚定，左边缘对齐按钮、底部贴近按钮上沿（约 8 px），不再悬空偏高；窄屏/手机保持居中显示。
- 后台同步：在浮窗或设置中点击“立即同步 / 恢复并完成同步”后，同步任务在后台运行。浮窗和设置界面都可立即关闭，关闭后同步继续进行，不再要求停留在弹窗里等待。
- 后台状态反馈：同步进行时左下角同步按钮显示进度指示；重新打开浮窗可看到正在后台同步、取消入口与上次结果；主界面或设置均已关闭时，完成/失败会显示带“查看”入口的简短提示（success/failure）；同步失败或待处理状态仍会刷新主机列表与状态。
- 设置页同步按钮显示“正在后台同步…”，同步期间设置窗口可正常关闭；取消操作在浮窗与设置中均保留。
- 同步单任务、窗口聚焦/恢复刷新、冲突/待处理阻断自动同步等 1.1.54 行为保持不变。
- 其余功能与 1.1.54 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容；同步协议、恢复码与密钥格式未变。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 462 项测试与 `flutter analyze` 通过（新增浮窗锚定位置、关闭浮窗后台继续同步与完成提示、关闭设置后后台继续同步、后台取消/状态恢复测试）；Rust 核心本轮未改动。
- 主分支 CI `50645876114` 与标签工作流 `50648400558` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`，重新下载后 SHA-256 全部通过，IPA 版本为 1.1.55 (188)，APK 含 classes.dex 与三 ABI Rust 核心库。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。浮窗位置、后台同步与提示由 Flutter 自动化测试覆盖，真实桌面窗口与真实 GitHub 双设备同步手感仍需实机验收。
