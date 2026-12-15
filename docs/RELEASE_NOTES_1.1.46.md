# W Term 1.1.46 发布说明

W Term 1.1.46（构建 179）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 首页“最近使用”：仅在本机加密保存成功连接的已保存主机记录（hostId 与时间戳），去重并最多保留 8 条、首页显示最近 5 条；临时连接和失败尝试不记录。支持“清除最近使用”，加载主机时自动清理已删除主机的失效引用，记录不进入同步载荷。
- 终端输出尾帧：新增可测试的终端输出泵送逻辑与单元测试，验证正常远端 EOF 会先排空所有已排队帧（包括跨帧 UTF-8 字节）再关闭；显式断开仍立即停止。新增回环 SSH 夹具 `tail-eof` 与忽略测试验证真实远端 EOF 尾帧完整到达且不触发快速停止。
- 文档与验收记录：新增 `docs/PERFORMANCE_NOTES.md`（D1/D2 状态拆分、低风险优化、三次本地终端搜索/高亮微基准中位数与未执行的真机性能实验）和 `docs/DEVICE_ACCEPTANCE.md`（D3 四端真机与隔离弱网矩阵，当前环境受限项明确标为未执行）。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库与同步数据保持兼容。
- 最近使用记录仅本机加密存储，不参与 GitHub 加密同步。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 434 项测试与 `flutter analyze` 通过。
- Rust 库测试 127 项通过 / 20 项忽略，`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过。
- 新增终端输出泵送单元测试与回环 SSH `tail-eof` 夹具测试通过。
- 主分支三端构建通过后再发布标签构建；Android CI 校验固定签名指纹，发布附件经 `verify-release-artifacts.sh` 校验并生成 `SHA256SUMS.txt`。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验在当前环境无真机/性能采集设备，仍标记为环境受限未执行：macOS/Windows/iOS/Android 真机输入、窗口、生物识别、系统授权、后台与更新；双设备 GitHub 同步弱网恢复；真实设备安装覆盖升级与至少四周日用记录。
