# W Term 1.1.66 发布说明

W Term 1.1.66（构建 199）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 本轮修复

- **横屏键盘下的手机终端高度**：手机第二行固定 44 高，工具栏不再叠加外层上下内边距；按窗格实际可用高度动态安排辅助行，始终为终端保留至少一整行，空间紧张时优先隐藏固定命令，再按需隐藏补全、底部快捷键与撰写栏。紧凑撰写栏改为 40 高单行，键盘收起后所有辅助行自动恢复，不修改用户开关。
- **极窄分屏工具栏**：按窗格实际宽度分档，窄于 340 时把文件、侧栏、退出聚焦与快捷键收进“窗格操作”菜单或底部快捷键条；行内快捷键仅在窗格足够宽时使用，402 宽 50/50 分屏不再溢出，关键操作仍可到达。
- **右栏面板一致性**：面板内容、按钮提示与开关判断统一跟随当前活动会话；点另一个窗格后，该窗格第一次点“收起”即关闭。按钮在按下时记录意图，正文激活不会把“打开”误判成“关闭”。聚焦模式下覆盖式右栏在栏头提供退出聚焦入口，退出后保留面板。
- **深链接保存**：`wterm://connect` 预填表单按新建语义保存，不再被当成已删除主机；已保存主机的编辑仍使用三方合并。
- **代理绑定重试**：主机与身份已保存但代理绑定失败时，表单进入“仅重试代理绑定”状态并冻结已提交字段、清除明文密码；重试只重绑代理，不重复创建主机或身份，取消时提示主机已保存。
- **macOS 安全容器**：空字符串、数字、布尔、数组、对象等异常项一律判为损坏并只读保护，原始数据逐字节保留；合法的 `null` 删除标记继续有效。
- **GitHub 同步**：祖先核对改用 compare API 一次判定，修复提交历史超过 64 条后一直提示“提交历史超过核对上限，无法同步数据”的问题。

## 兼容性与升级

- 无数据格式、设置项或协议变化；主机、身份、布局、保险库、同步、AI 配置与历史保持兼容。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 **524 项**测试与 `flutter analyze` 通过，新增横屏键盘高度、小横屏、窄分屏、面板归属、聚焦覆盖面板、深链接新建、代理重试、容器类型与双击时钟用例。
- Rust **133 passed / 20 ignored**（新增 80 个远端提交的同步核对回归），`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 主分支 CI [51361120749](https://github.com/WuBarlynn/W-term/actions/runs/51361120749) 全绿（`a1a64f7`）；标签工作流 [51368202913](https://github.com/WuBarlynn/W-term/actions/runs/51368202913) 的 windows、android、linux x64/arm64 成功，validate 与 apple-release 在排队阶段因 macOS runner 容量被取消，publish 跳过。iOS 未签名 IPA 改用本机同一 `scripts/package-ios-unsigned.sh` 从 `a1a64f7` 构建（1.1.66 / 199 / arm64），与本次 run 的 Windows/Android/Linux 产物及本机稳定证书签名的 macOS DMG 一起通过 `scripts/verify-release-artifacts.sh 1.1.66 199` 后发布。
- Release 共 9 个附件。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 版本 1.1.66 (199)、arm64；APK 含 classes.dex 与三个 ABI 的 `libapp.so`/`libwterm_core.so`；Linux 双架构含 `wterm.desktop` 与版本串；两个 macOS DMG 版本 1.1.66 (199)、架构正确，通过 `codesign --verify --deep --strict`，leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 尚未完成的验收

D3 真机验收矩阵仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md`。真实输入法、键盘起落、安全区内实际列行数、横屏带键盘高度与平板/桌面宽度边界仍需真机确认。
