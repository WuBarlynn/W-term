# W Term 1.1.63 发布说明

W Term 1.1.63（构建 196）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点改进

- 减少 macOS 更新后的钥匙串授权弹窗：新增 `WTermSecureStorage` 包装器。macOS 上原本分散在约 7 个 `flutter_secure_storage_service` 钥匙串项（自动备份密钥、命令历史密钥、主机指纹、AI 配置、MCP 令牌/审批、最近主机、旧主机/文件夹存储）中的设置，现统一读写单个 `W Term 安全存储` 容器项 `wterm.secure-container.v1`。
- 惰性迁移：首次读取旧钥匙串项时读取原值并复制到单容器，旧项保留但后续不再访问；不丢失同步、AI、MCP、主机指纹、命令历史或自动备份密钥。迁移完成后，后续启动和更新只访问一个容器项：签名身份变化时最多一次授权提示；保持同一稳定签名证书（`W Term Vault Code Signing`）时不再弹窗。
- 其他平台保持原有存储实现不变；容器读写通过进程内串行队列保护，测试环境通过安全存储平台实例变化自动重置缓存。
- 其余功能与 1.1.62 一致。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据、AI 配置与对话历史保持兼容，无数据格式变化。
- 第一次从旧版本升级到 1.1.63 时，旧钥匙串项仍会在首次使用/迁移时各请求一次授权；点击“始终允许”或“允许”完成迁移后，后续版本只使用单个容器项。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 500 项测试与 `flutter analyze` 通过（新增 `test/secure_store_test.dart` 覆盖旧键迁移到单容器、删除旧键后从容器恢复与删除墓碑）。
- 主分支 CI [51000885591](https://github.com/WuBarlynn/W-term/actions/runs/51000885591) 全绿；标签工作流 [51004746111](https://github.com/WuBarlynn/W-term/actions/runs/51004746111) 的 validate/windows/android/linux/apple-release 全部成功，publish 排队期间按回退流程使用本次 CI 构建产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 本地校验并发布。Release 附件包含 macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`；重新下载通过 `shasum -a 256 -c SHA256SUMS.txt` 与 `scripts/verify-release-artifacts.sh 1.1.63 196`，IPA 版本 1.1.63 (196)，APK ABI/版本与固定签名校验通过，两个 macOS App 通过 `codesign --verify --deep --strict` 并签名自本机受信任证书（designated requirement leaf `df8e0619fa950313da156675f69c72e0f54f76a9`）。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。真实 macOS 钥匙串首次迁移与稳定签名 Secret 配置后的零弹窗效果仍需实机确认。
