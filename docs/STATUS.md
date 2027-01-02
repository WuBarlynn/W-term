# 开发与验证记录

更新日期：2027-01-02。当前版本：1.1.68 (201)。1.1.67 后续计划中的审批、停止、连接归属、追问顺序、历史范围、上下文快照、工具结果、侧栏隔离、自动同步写入和单文件下载失败提示已落到 `main`。1.1.67 的按主机绑定对话保持有效。**同步仅保留 GitHub**。**仍不是已通过 P2 真机日用验收的最终版**。

## 1.1.68 AI 审批、停止、对话范围与操作核对（2027-01-02）

- 审批：设置页在环境加载完成前不能保存，切换环境保留草稿；每次决策带原因、来源、配置版本和目标连接。只读模式自动批准既有诊断白名单，并精确放行无参数 `pwd` 与 `ls -la`。高危命令仍强制确认，默认仍为每次询问。
- 停止：停止立即释放输入，取消本轮审批和后续工具；已提交后台命令只停止等待。手动后台执行不再占用聊天忙态。Shift+Enter 插入换行，不发送。
- 归属：请求绑定发起时的连接与会话代次；切换窗格后旧回调不会写入新连接。草稿按连接保存在内存。临时会话对话键包含端口，旧无端口键仅在端口 22 继续匹配。监控、tmux 与后台面板按连接代次丢弃过期结果。
- 对话：追问请求以当前问题结尾；默认只导出/导入当前主机对话；历史按对话 ID 写入；上下文预览与发送使用同一快照，出站前脱敏。失败轮次可重试，命令卡可编辑后重新审批。
- 工具结果：后台命令走结构化结果，记录 stdout/stderr、可空退出码、超时与截断；非零或状态未知不标成功。
- 同步与下载：自动同步先写盘再改内存；桌面单文件下载在选定路径后才发布任务，失败留在全局入口。
- 本机接口：回环地址允许空 API Key，且不发送空 Authorization 头。
- 验证：Flutter 全量 **596 项**测试与 `flutter analyze` 通过；Rust **134 passed / 21 ignored**，fmt/clippy、`scripts/test-core.sh` 与 `scripts/test-vault-bridge.sh` 通过。真机 N04/N05/D3、真实模型与双设备同步未验收。
- 发布：主分支 CI [53284047002](https://github.com/WuBarlynn/W-term/actions/runs/53284047002) 上 `validate` / `windows` / `android` / Linux x64 / Linux arm64 的 job `conclusion` 均为 `success` 后打 `v1.1.68`。标签工作流 [53287204331](https://github.com/WuBarlynn/W-term/actions/runs/53287204331) 的 `validate`、`windows`、`android`、Linux x64/arm64、`apple-release`、`publish` 均为 `success`。`linux / publish` 因未传入 `release_tag` 为 `skipped`，Linux 包由顶层 `publish` 上传。Release：https://github.com/WuBarlynn/W-term/releases/tag/v1.1.68 。重新下载后 `scripts/verify-release-artifacts.sh 1.1.68 201` 通过。macOS DMG 为 CI 临时证书。详见 `docs/GROK_HANDOFF_AFTER_PLAN.md`。

## 1.1.67 AI 对话按主机绑定（2026-12-24）

- 数据模型：`AiConversation` 新增 `host`（稳定绑定键：已保存主机为 `id:<hostId>`，临时会话为 `endpoint:<user>@<host>`）与 `hostName`（界面显示名）；JSON、同步 8 分片与导出/导入均保留这两个字段，旧数据缺少字段时按未绑定处理。
- 历史隔离：AI 面板加载、同步刷新、历史弹窗、自动选中、选择/删除与导入结果都只针对当前主机；新建或更新对话时写入当前主机绑定，其他主机的对话仍保留在存储与同步中。
- 旧对话迁移：升级前没有主机字段的对话在首次被某个主机打开时自动归属到该主机并回写，之后只在该主机显示，不再作为公共对话出现在其他主机。
- 切换窗格：右栏 AI 面板随活动窗格切换 `TerminalSession` 时，取消正在进行的请求、清空当前对话并按新主机重新加载；同一主机的重连保持原对话。
- 界面：AI 面板标题显示当前主机（如 `root@aliyun`），历史弹窗标题显示 `历史对话 · <主机>`，便于确认绑定对象。
- 存储校验：Rust `Conversation` 接受可选 `host`/`hostName` 并校验长度与 NUL 字符，拒绝非法绑定；旧版对话 JSON 继续通过。
- 验证：Flutter 全量 **527 项**测试与 `flutter analyze` 通过（新增主机隔离、旧对话迁移、编码/同步分片保留绑定用例）；Rust 全量通过（含对话绑定校验）。
- 发布：[v1.1.67](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.67) 完成。主分支 CI [51515924566](https://github.com/WuBarlynn/W-term/actions/runs/51515924566) 全绿（`efead81`）；标签工作流 [51519387745](https://github.com/WuBarlynn/W-term/actions/runs/51519387745) 的 validate、windows、android、linux x64/arm64、apple-release 与 publish 全部成功并由 CI 自动发布。由于仓库未配置 `MACOS_SIGNING_CERT_P12`/`MACOS_SIGNING_CERT_PASSWORD` Secret，CI 回退到临时自签名证书（DMG leaf `6e5553e1…`），不符合稳定签名要求；已将两个 macOS DMG 替换为本机 `W Term Vault Code Signing` 稳定证书签名版本并重新生成 SHA256SUMS。重新下载 9 个附件后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 为 1.1.67 (200)；APK 含 classes.dex 与三个 ABI 的 `libapp.so`/`libwterm_core.so`；Linux x64/arm64 均含 `wterm.desktop` 与版本串；替换后的两个 DMG 版本 1.1.67 (200)、架构正确，通过 `codesign --verify --deep --strict`，designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。后续发布前需在仓库 Secrets 配置稳定证书，避免 CI 自动发布再次使用临时证书。

## 1.1.66 横屏有效行数、窄分屏与同步核对（2026-12-23）

- 手机有效面积（U1）：手机第二行固定为 44 高（横屏第一行仍 38），去掉外层上下内边距；新增窗格级 `_chromePlan`，按实际可用高、字号行高、终端留白和用户底部留白计算，优先保证终端至少一整行，空间不足时先隐藏固定命令行，再按需隐藏补全行、底部快捷键与撰写栏；这些隐藏只作用于当前帧，键盘收起后自动恢复且不写回用户开关。紧凑撰写栏改为单行、`isCollapsed` 输入框与 `shrinkWrap` 发送按钮，实测 40 高（667×375、键盘 220 时终端仍有 18 逻辑像素可用高）。
- 窄分屏（U2）：工具栏按当前窗格宽度分档，`< 340` 时将文件、侧栏、退出聚焦与行内快捷键收进“窗格操作”菜单或底部快捷键条；行内快捷键仅在窗格 `>= 520` 时使用，极窄横屏不再出现“上方放不下、下方又被排除”的情况；新增菜单项“侧边栏”“退出聚焦模式”。402 宽 50/50 分屏不再溢出且文件面板可从菜单打开。
- 面板归属（U3）：面板内容、按钮提示与开关判断统一以当前活动会话为准；新增 `_PanelActionButton` 在按下时快照开/关意图，正文激活导致的工具栏重建不会把“打开”变成“关闭”；聚焦模式下覆盖式右栏在栏头提供唯一退出聚焦入口，退出后保留面板。
- 链接与主机保存（D1/D2）：深链接预填以 `startsAsNew` 打开身份编辑器，首次保存不携带编辑基线（新建语义），已保存主机仍走 checked 合并；代理绑定失败后进入“仅重试代理绑定”状态，冻结已提交的主机字段、清除明文密码、按钮改为“重试代理绑定”，重试只重绑代理，不重复保存主机或身份，取消时提示主机已保存。
- 安全容器（D3）：只有底层 `null` 视为不存在；空字符串、数字、布尔、数组、对象等非字符串项一律判为损坏并进入只读保护，原始字节保持不变；合法 `null` 删除标记继续保留，追加写入与墓碑逻辑不变。
- 同步核对：`GitHub::contains` 由逐个父提交（最多 64 次）改为一次 `/compare/{base}...{head}` 请求判定祖先关系（`ahead/identical` 为祖先，`behind/diverged` 为分叉，404 为不存在），修复长历史仓库一直提示“提交历史超过核对上限，无法同步数据”；新增 80 个远端提交的回归用例。
- 测试质量（T1）：`HostsPage` 增加可注入时钟，新增单击、超时后再次点击、阈值内双击与切换主机四类断言；新增 874×402 键盘 230、667×375 键盘 220、402 宽分屏、面板归属、聚焦覆盖面板、深链接新建、代理重试与容器类型用例。
- 验证：Flutter 全量 **524 项**测试与 `flutter analyze` 通过；Rust **133 passed / 20 ignored**，`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过。
- 发布：[v1.1.66](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.66) 完成。主分支 CI [51361120749](https://github.com/WuBarlynn/W-term/actions/runs/51361120749) 全绿（`a1a64f7`）；标签工作流 [51368202913](https://github.com/WuBarlynn/W-term/actions/runs/51368202913) 的 windows、android、linux x64/arm64 成功，validate 与 apple-release 在排队阶段因 macOS runner 容量被取消（未执行步骤），publish 跳过。iOS 未签名 IPA 在本机用同一 `scripts/package-ios-unsigned.sh` 从 `a1a64f7` 构建（1.1.66 / 199 / arm64），与本次 run 的 Windows/Android/Linux 产物及本机稳定证书签名的 macOS arm64/Intel DMG 一起通过 `scripts/verify-release-artifacts.sh 1.1.66 199` 后创建并公开 Release。重新下载 9 个附件后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 为 1.1.66 (199) arm64；APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`；Linux x64/arm64 均含 `wterm.desktop` 与版本串；两个 macOS DMG 内 App 版本 1.1.66 (199)、架构正确，通过 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 1.1.65 手机第二行尺寸、分隔与循环回归（2026-12-23）

- 第二行尺寸：横屏手机第一行按 38、第二行 44 排布（开启紧凑标签时第一行 30），竖屏第二行同样 44；手机终端与工具栏之间增加一条基于终端前景色的 10% 低对比分隔线，栏内按钮底色不再叠加。
- 触控区：手机第二行的文件、侧栏、AI/MCP 记录、广播、停止、更多与聚焦退出按钮扩大到 36–38；横屏快捷键保持 44×32 与横滑，不改变发送、失效、广播与焦点逻辑。
- 标签拖动图标：由 14 号整色改为 12 号 55% 不透明度，固定 18×32 命中区；`ReorderableDragStartListener` 与“拖动排序”提示保留。
- 回归：新增“10 次聚焦/右栏开关循环”用例，断言同一 `TerminalPane` 实例、同一撰写草稿、仅一个 `TerminalView`、无异常；与 1.1.64 的旋转、抽屉、边距、横屏快捷键、文件面板开关用例共同通过。
- 验证：Flutter 全量 **512 项**测试与 `flutter analyze` 通过；Rust 本轮未改动，基线 **132 passed / 20 ignored**，fmt/clippy 通过。
- 发布：[v1.1.65](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.65) 完成。主分支 CI [51319919189](https://github.com/WuBarlynn/W-term/actions/runs/51319919189) 全绿；标签工作流 [51333419958](https://github.com/WuBarlynn/W-term/actions/runs/51333419958) 的 validate、windows、android、linux x64/arm64 成功，apple-release 连续三次在排队阶段因 macOS runner 容量被取消（每次约 15 分钟后 cancelled，未进入任何步骤），为避免取消后自动发布覆盖手工组装，最终取消该 run；iOS 未签名 IPA 在本机用同一 `scripts/package-ios-unsigned.sh` 从 `ea2c371` 构建并通过版本/架构校验。随后用本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG、本地 IPA 与本次 run 的 Windows/Android/Linux 产物运行 `scripts/verify-release-artifacts.sh 1.1.65 198`，全部通过后创建并公开 Release。重新下载 9 个附件后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK；IPA 为 1.1.65 (198) arm64；APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`；Linux x64/arm64 均含 `wterm.desktop` 与版本串；两个 macOS DMG 内 App 版本 1.1.65 (198)、架构正确，通过 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 1.1.64 手机排版、状态保持与数据安全复核（2026-12-23）

- 终端状态保持（M0）：`_TabView` 改为单一稳定子树（Stack → Positioned → Padding → Offstage → ExcludeFocus → 窗格树），聚焦模式、右侧栏开关、横竖屏旋转只改变边距与可见性，不再把 `TerminalPane` 搬到新的父树；撰写栏草稿、焦点、选区、历史回滚位置与光标随窗格保留。面板全屏覆盖时 `_showPanel` 主动 `unfocus` 并 `ExcludeFocus`，键盘输入不会进入被遮挡终端；退出覆盖不会自动弹出键盘。
- 手机布局（M1/M2/M4）：`Workspace.build` 统一计算设备与容器信息（手机以整窗短边 < 600 判定，且不受键盘压缩影响）；手机两个方向都使用 `Scaffold.drawer`，抽屉外宽 = 292 内容 + 左安全区并保留外部关闭区，不再常驻 256 宽主机树或 48 宽窄栏；右侧栏 `split >= 850` 排除手机；空态“选择已有主机”与“定位主机”（抽屉未挂载时先打开再定位）同步。手机强制紧凑工具栏，第二行承载文件、侧栏、AI/MCP 记录、广播停止与更多；横屏把九个快捷键（同一 `_shortcutStrip` 部件）移入第二行中段，竖屏保留 46 高底栏；聚焦退出改为第二行图标，仅空态与全屏面板保留浮动退出。
- 边距（M3）：手机终端四边 12 → 6（底部叠加用户 `bottomPadding`），桌面保持 12；已保存字号/行高/字重/字体与系统缩放不变，未改默认 13。
- 右栏开关（R5）：工具栏 AI/监控/tmux/文件按钮改为按状态切换，用 `_panelSessionId` 记录面板所属会话，避免指针按下先激活窗格导致“打开”被误判成“关闭”；菜单项保持幂等打开。桌面并排面板打开时终端保持可见可聚焦（仅覆盖式面板 Offstage）。
- 广播确认（R1）：弹窗前冻结会话 ID 与实际 `_Session`/连接实例，确认后逐项比对；新增、替换、重连或断开会中止并提示重新确认，广播成员只来自已确认快照。
- macOS 单容器（R2）：`WTermSecureStorage` 区分“不存在/合法空表/未知版本/损坏”；未知版本与损坏只读且写操作报错，原始字节不变；写入先克隆、成功后原子替换缓存，失败强制下次重读且不发布失败值；删除保留墓碑，旧单项不会在下次启动复活。
- 深链接（R3）：新增 `linkPrefill` 连接意图，只有“从已保存主机发起”才做已删除检查与刷新；`wterm://connect` 预填走原有表单/确认流程，取消零写入。
- 主机写入（R4）：Rust 新增 `vault_save_host_checked`，在事务内对编辑基线与最新记录做三方合并：本表单未改字段保留最新值，双方改同一字段或记录已删除则整体回滚（含同事务新身份），不再用打开时的收藏/Wiki 覆盖其他窗口或同步结果。`HostEditor` 代理绑定失败后复用已保存主机与身份重试，不再重复创建；新建空文件夹改为 `vault_add_folder` 对最新列表原子追加，重名不重复。
- MCP（R6/R7）：`read_file` 改为原生 `read_remote_file_limited`，元数据超限提前拒绝、读取最多“上限 + 1 字节”兜底并校验读取期间文件未变，不再先下载完整临时文件；`open_terminal` 等待绑定到本次连接 attempt，超时只取消匹配尝试，迟到的确认/交接不会创建多余会话。
- 验证：Flutter 全量 **511 项**测试与 `flutter analyze` 通过（新增 `test/state_retention_test.dart` 6 项、`test/handoff_scope_test.dart` 广播/深链接 2 项、`test/secure_store_test.dart` 未知版本/损坏/写失败 3 项）；Rust 库测试 **132 passed / 20 ignored**（新增编辑合并与文件夹追加用例），`cargo fmt --check` 与 `cargo clippy --all-targets -- -D warnings` 通过。
- 发布：[v1.1.64](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.64) 完成。主分支 CI [51297305129](https://github.com/WuBarlynn/W-term/actions/runs/51297305129) 全绿；标签工作流 [51303798446](https://github.com/WuBarlynn/W-term/actions/runs/51303798446) 的 validate、windows、android、linux x64/arm64 成功，apple-release 首次因 macOS runner 容量取消、单独重跑后成功；publish 排队时取消自动发布，使用本次 run 的 iOS IPA/Windows/Android/Linux 产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 在本地组装，通过 `scripts/verify-release-artifacts.sh 1.1.64 197` 后创建并公开 Release。重新下载 9 个附件后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过；IPA 版本 1.1.64 (197)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构含 `wterm.desktop` 与版本串；两个 macOS DMG 内 App 通过 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 1.1.63 macOS 钥匙串单容器与迁移（2026-12-22）

- 问题定位：macOS 上各模块分别以 `flutter_secure_storage` 默认服务写入独立钥匙串项（现有 `wterm.auto-backup.key.v1`、`wterm.command-history.key.v2`、`wterm.known-hosts.v1`、`wterm.ai-profiles.v1`、`wterm.mcp.token.v1`、`wterm.mcp.approval.v1`、`wterm.recent-hosts.v1` 等约 7 项）；登录钥匙串的旧式 ACL 绑定应用代码签名 requirement，更新后每个未授权项都会单独弹出“W Term 想要访问你的钥匙串中的密钥 `flutter_secure_storage_service`”密码框。
- 单容器实现：新增 `lib/app/secure_store.dart` 的 `WTermSecureStorage extends FlutterSecureStorage`；macOS 上所有生产模块（自动备份密钥、命令历史密钥、主机指纹、AI 配置、MCP 令牌/审批设置、最近主机、旧主机/文件夹存储）统一经该包装器读写一个 `wterm.secure-container.v1` 容器项（服务名 `W Term 安全存储`），容器内为版本 1 JSON `{v:1, items:{...}}`，删除记录为 `null` 墓碑。其他平台直接委托原 `FlutterSecureStorage` 行为不变。
- 惰性迁移与并发：首次读取旧键时按原样读取旧项，命中后写入单容器并缓存；之后只读单容器，旧项保留但不再访问（避免删除旧项再次触发授权）。读写通过进程内串行队列保护；通过 `FlutterSecureStoragePlatform.instance` 变化自动重置缓存以兼容测试 mock。
- 效果：每个设置项仍保持原有语义与数据，不丢失同步/AI/MCP/主机指纹/历史/备份密钥；钥匙串授权从“每次更新后每项一个请求”减少为迁移时对实际使用的旧项各一次、之后单容器（同一稳定签名证书下零请求；若签名身份变化最多一次）。文档 `docs/MACOS_SIGNING.md` 说明稳定证书 Secret 配置。
- 验证：Flutter 全量 **500 项**测试与 `flutter analyze` 通过（新增 `test/secure_store_test.dart` 验证多旧键迁移进单容器、删除旧键后新实例从容器读取、删除墓碑生效；既有 host/trust/mcp/ai/vault/recent hosts 测试通过）；Rust 核心本轮未改动，CI 继续运行 **130 passed / 20 ignored**、fmt/clippy 校验。
- 发布：[v1.1.63](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.63) 完成。主分支 CI [51000885591](https://github.com/WuBarlynn/W-term/actions/runs/51000885591) 全绿；标签工作流 [51004746111](https://github.com/WuBarlynn/W-term/actions/runs/51004746111) 的 validate、windows、android、linux x64/arm64、apple-release 全部成功，publish 排队期间取消自动发布，用本次 CI 的 iOS IPA/Windows/Android/Linux 产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 本地组装并通过 `scripts/verify-release-artifacts.sh 1.1.63 196` 后公开 Release。下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，9 个附件齐全；IPA 版本 1.1.63 (196)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构含 `wterm.desktop`；两个 macOS DMG 内 App 通过 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`。

## 1.1.62 macOS 更新隔离/稳定签名与 AI/MCP 命令显示（2026-12-22）

- 问题定位：本机复现显示用户通过 Edge/应用内更新下载的 `wterm-macos-1.1.61-194-arm64.dmg` 被 macOS 写入 `com.apple.quarantine`（应用内下载的临时 DMG 同样带 `com.apple.quarantine ...;W Term;`），复制到 `/Applications/W Term.app` 后继承隔离属性；同时 CI 每次构建都用 `openssl req` 生成仅 2 天有效的新临时自签名证书（每次 leaf 指纹不同，v1.1.60 与 v1.1.61 的 designated requirement 不同），系统日志出现 `amfid ... adhoc signed or signed by an unknown certificate chain` 与 `syspolicyd Prompt shown`，Gatekeeper 拒绝启动并提示无法打开/需要手动批准，且每次版本变化都重置证书信任与钥匙串 ACL。
- 更新安装：`update_checker.dart` 新增 `clearMacUpdateQuarantine`（macOS 原生 `dev.wterm/window.removeQuarantine` 调用 `removexattr` 移除 `com.apple.quarantine`，失败回退 `/usr/bin/xattr -d`）；`Workspace` 在验证 SHA256 后、`open` 更新 DMG 前调用并检查 `open` 退出码，随后提示将 W Term 拖入 Applications 替换；不再让新替换的 App 继承隔离属性。
- 稳定签名支持：`build.yml` 的 Apple release 签名步骤优先读取 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD` 并导入临时 keychain，校验 `scripts/macos-signing-fingerprint.txt` 中的证书 SHA-256 指纹 `47:D1:8B:00:81:17:BF:2A:CB:77:A7:7C:22:92:85:3A:94:25:A8:A9:46:EC:E8:34:BC:0E:72:11:38:07:11:6C` 后使用 `W Term Vault Code Signing` 稳定身份；未配置 Secret 时保留原临时自签名回退。
- AI/MCP 命令显示：新增 `lib/features/terminal_command_overlay.dart`，在终端窗格右上角显示可折叠的 **AI / MCP 执行记录**（来源标签、命令、执行中/完成/失败状态、输出预览，支持隐藏与打开后台终端输出）；`TerminalPane` 接入该浮层，按当前会话 connectionId 显示，前台终端与已提升到前台的后台 MCP 终端均可见，不向交互式 shell 提示符注入字符。
- MCP/AI 记录统一：`Workspace.mcpRunCommand`、`mcpKillProcess`、`mcpDockerAction`、`mcpListProcesses`/`mcpListDockerContainers`/`mcpGetMetrics` 监控命令与 `_mcpRunRemote`（tmux 操作与读取）改为通过 `backgroundTerminal.run(..., source: 'MCP')` 执行，进入后台终端面板与终端浮层；应用内 AI 的 `runTool` 与“后台终端执行”统一为 `source: 'AI'`；手动后台命令仍为 `手动`，共用 100 条上限与未读计数。
- 顶部入口：按用户要求移除会话栏右上角的普通后台终端快捷按钮（原 `top-background-terminal-button`，terminal 图标），右侧栏“后台”标签、AI 面板“打开后台终端”与终端浮层入口保留；顶部仅保留 `top-mcp-background-button` 用于 MCP 后台终端列表/接管。
- 验证：Flutter 全量 **499 项**测试与 `flutter analyze` 通过（新增 `terminal_command_overlay_test` 用例覆盖 AI/MCP 来源显示、展开输出、隐藏后新命令重现与过滤手动条目；`background_terminal_test.dart` 4 项通过）；Rust 核心本轮未改动，CI 继续运行 **130 passed / 20 ignored**、fmt/clippy 校验。
- 发布：[v1.1.62](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.62) 完成。主分支 CI [50986530784](https://github.com/WuBarlynn/W-term/actions/runs/50986530784) 全绿；标签工作流 [50990929899](https://github.com/WuBarlynn/W-term/actions/runs/50990929899) 的 validate、windows、android、linux x64/arm64、apple-release 全部成功，publish 排队期间取消自动发布以避免发布临时签名 DMG，使用本次 CI 的 iOS IPA/Windows/Android/Linux 产物与本机 `W Term Vault Code Signing` 稳定证书签名的 macOS arm64/Intel DMG 在本地组装并通过 `scripts/verify-release-artifacts.sh 1.1.62 195` 后创建/公开 Release。下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，9 个附件齐全；IPA 版本 1.1.62 (195)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构含 `wterm.desktop`；两个 macOS DMG 内 App 均满足 `codesign --verify --deep --strict` 且 designated requirement leaf 为 `df8e0619fa950313da156675f69c72e0f54f76a9`（本机受信任的 `W Term Vault Code Signing` 证书，SHA-256 `47:D1:8B:00:81:17:BF:2A:CB:77:A7:7C:22:92:85:3A:94:25:A8:A9:46:EC:E8:34:BC:0E:72:11:38:07:11:6C`）。

## 1.1.61 MCP 调用方确认、无需审批模式与外部 SSH 链接（2026-12-22）

- MCP 确认返回调用方：`mcp_server.dart` 移除工具侧确认依赖，`tools/call` 在默认确认模式下对危险工具或高危 `send_terminal`（`enter` 不为 false）/`run_command` 不执行，而是返回 `structuredContent.requiresConfirmation=true`、`confirmationToken`、`summary` 与 120 秒有效期，并在 `content[0].text` 说明由调用方 AI 向用户确认后以相同工具与参数附带 `confirmation_token` 重试；令牌绑定工具名与规范化参数、单次使用、过期/参数变化/重复使用返回新的确认要求；`tools/list` 为相关工具 schema 注入 `confirmation_token`，`initialize` 指令与工具描述同步说明。
- 无需审批模式：`McpServer.requireConfirmation` 默认开启，持久化到安全存储 `wterm.mcp.approval.v1`（`required` / `none`）；MCP 服务弹窗新增 `mcp-require-confirmation-switch` 开关，切换时清理未用确认令牌；关闭后危险工具直接执行，`app_status` 返回 `requiresConfirmation` 当前模式；主机指纹确认与交互式认证仍保留 W Term 原生安全边界。
- MCP 工具扩展：新增远程文件 `write_file`（256 KiB、已有文件乐观冲突检查）/`make_directory`/`rename_path`/`delete_path`，片段 `save_snippet`/`delete_snippet`，监控操作 `kill_process`（信号白名单）/`docker_action`（动作白名单），tmux `list_tmux_sessions`/`capture_tmux_pane`/`create_tmux_session`/`rename_tmux_session`/`kill_tmux_session`，转发 `list_forwardings`/`start_forward`/`stop_forward`，工作区 `list_tabs`/`list_identities`/`list_folders`，主机 `save_host`（仅元数据，保留未传入的 environment/icon）/`delete_host`，同步 `run_sync`/`list_sync_history`/`list_sync_conflicts`/`resolve_sync_conflict`/`restore_sync_revision`，以及 `prompts/list`/`prompts/get`（3 个提示词）；Workspace 实现全部分支并做参数/路径/ID 校验；`save_host` 更新已有主机时保留 `environment` 与 `icon`。
- 外部 SSH 链接：`deep_links.dart` 新增 `ExternalSshRequest` 与 `parseExternalSshUri`/`parseExternalSshLink`，支持标准 `ssh://`（主机/端口/用户名/一次性密码或 Token/名称）、Xshell（`xshell://` 嵌套 `ssh://`、`url`/`target`/命令/host 查询参数）与 iTerm2（`iterm2:/command?c=ssh ...` 仅允许 `-p`/`-l`/`-4`/`-6`/`-v`/`-q`，拒绝元字符与未知选项、`iterm2://ssh://...`）；拒绝百分号编码/控制字符主机、非法端口与显式 `:0`，支持 IPv6 方括号，异常链接安全返回 null。Workspace `_deepLinkReceived` 处理外部链接，`_openExternalSsh` 优先匹配已保存主机身份（无链接密钥时），否则弹出 `external-ssh-dialog` 预填用户名与一次性密码/Token（仅内存，不写入主机库），通过 `_pendingExternalSsh` 以临时连接意图建立会话并在取消/报错/结束时清空密钥；补上 Workspace 初始 `pendingDeepLink` 冷启动消费。
- 桌面协议注册：`macos/Runner/Info.plist` 增加 `ssh`/`xshell`/`iterm2` URL Scheme；Windows `installer/wterm.iss` 写入 HKCU URL Protocol，`windows/runner/main.cpp` 调用 app_links `SendAppLinkToInstance()` 把新链接转发到已运行窗口；新增 `linux/dev.wterm.wterm.desktop`，`scripts/package-linux.sh` 打包为 `wterm.desktop` 并附 `xdg-mime` 注册说明；文档新增 `docs/EXTERNAL_SSH_LINKS.md`。
- 验证：Flutter 全量 **498 项**测试与 `flutter analyze` 通过（新增 `deep_links_test.dart` 3 项：外部 SSH 凭据与安全字段、Xshell/iTerm2 包装解析、桌面启动参数；`mcp_server_test.dart` 扩展至 5 项：工具/资源/prompts、HTTP 认证、确认令牌单次使用与参数绑定、无需审批模式、后台终端弹窗）；Rust 核心本轮未改动，CI 继续运行 **130 passed / 20 ignored**、fmt/clippy 校验。
- 发布：[v1.1.61](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.61) 完成。主分支 CI [50952715658](https://github.com/WuBarlynn/W-term/actions/runs/50952715658) 全绿（validate/windows/android/linux）；标签工作流 [50956570975](https://github.com/WuBarlynn/W-term/actions/runs/50956570975) 的 validate、windows、android、linux x64/arm64、apple-release 全部成功，publish 因 macOS arm64 runner 容量限制被取消，按既定回退流程下载该次构建产物在本地组装、运行 `scripts/verify-release-artifacts.sh 1.1.61 194` 校验后创建并公开 Release。下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`），IPA 版本 1.1.61 (194)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle/ELF/版本字符串与新增 `wterm.desktop` 核对通过。

## 1.1.60 本地 MCP 服务、当前/后台终端与前台接管（2026-12-21）

- 本地 MCP Server：新增 `lib/app/mcp_server.dart`，桌面端解锁后由 Workspace 挂载在 `127.0.0.1`（默认 18765，占用自动顺延）；支持 Streamable HTTP `/mcp`（JSON-RPC `initialize`/`tools/list`/`tools/call`/`resources/list`/`resources/templates/list`/`resources/read`/`ping`）与兼容 SSE `/sse` + `/messages`；Bearer token / `X-WTerm-MCP-Token` / `token` 查询参数认证，令牌存系统安全存储；`detach` 关闭监听与 SSE 客户端。
- 当前窗口能力：`get_active_context`、`read_terminal`（`tail`/`scope=visible`/`redact`）、`send_terminal`、`run_command`、`list_windows`、`list_hosts`/`get_host`、`list_sessions` 与资源 `wterm://windows/main/active-terminal`、`wterm://sessions/{id}/terminal` 等；`TerminalSession.readBufferText` 合并软换行、裁剪尾部空视口行并支持 tail/visible 高效读取。
- 后台 MCP 终端：`_Session` 增加 `background`/`mcpClient`/`mcpTitle` 元数据；`connect` 通过 `_pendingMcpConnect` 支持不创建标签页的后台 SSH 会话（需要已保存身份，未知指纹/认证仍走原生确认），`open_terminal` 默认 background=true；会话由 Workspace `sessions` 持久持有，MCP HTTP 断开不影响。
- 前台接管：`bring_terminal_to_front` 与顶部 `top-mcp-background-button`（徽标数量）打开 `McpBackgroundDialog`（`lib/features/mcp_background_dialog.dart`）实时列出后台终端客户端/主机/状态/输出预览；点击“打开到前台”调用 `_promoteMcpSession`，复用同一 `_Session`/`TerminalSession` 与连接、保留缓冲、设置 `background=false`、创建/聚焦标签并退出聚焦模式；原会话 ID 不变，MCP 侧继续读写；关闭前台会话需 `mcpConfirm` 界面确认。
- 工具与安全：提供 `list_files`/`read_file`、`list_snippets`、`list_processes`/`list_docker_containers`/`get_metrics`、`sync_status`、`list_background_terminals`、`close_terminal`；高危 `send_terminal`/`run_command` 在界面弹窗确认；不返回任何密钥/令牌/恢复码；设置 → 常规新增“MCP 服务”入口显示地址/令牌并可复制连接信息；完整说明见 `docs/MCP.md`。
- 验证：Flutter 全量 **493 项**测试与 `flutter analyze` 通过（新增 `mcp_server_test.dart` 3 项：协议工具/资源、HTTP 401/200、后台终端弹窗实时列表/打开/关闭；`terminal_session_offline_test.dart` 新增缓冲 tail/visible 读取测试）；Rust 核心未改动。
- 发布：[v1.1.60](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.60) 完成。主分支 CI [50948214449](https://github.com/WuBarlynn/W-term/actions/runs/50948214449) 全绿；标签工作流 [50952679717](https://github.com/WuBarlynn/W-term/actions/runs/50952679717) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.60 193` 通过，IPA 版本 1.1.60 (193)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle/ELF/版本字符串核对通过。

## 1.1.59 检查更新 403 修复与发布页回退（2026-12-21）

- 原因：`checkForUpdate` 直接请求未认证的 `https://api.github.com/repos/WuBarlynn/W-term/releases/latest`，GitHub 对匿名 API 按 IP 限制 60 次/小时；共享出口 IP 或频繁重启应用会触发 403，原实现直接报“GitHub 更新服务返回 403”。
- 修复：`update_checker.dart` 在 API 非 200 或网络错误时回退到 `https://github.com/WuBarlynn/W-term/releases.atom` 解析最新版本/发布说明，再请求 `releases/expanded_assets/<tag>` HTML 解析各平台附件并生成 `UpdateAsset`；API 返回 403/429 后本次运行内暂停 API 30 分钟直接走回退；API 200 且版本不新时直接返回最新，不额外请求回退通道；附件页失败时仍返回版本信息并允许打开发布页。
- 解析器：新增 `parseUpdateReleaseAtom`、`parseReleaseAssetsHtml`、HTML 实体解码与纯文本转换；所有平台（macOS/Windows/Linux/Android）共用检查逻辑，下载仍走 GitHub Release 重定向、SHA256SUMS 校验与原有安装流程。
- 验证：Flutter 全量 **489 项**测试与 `flutter analyze` 通过（新增 Atom/附件 HTML 解析、本地 HTTP 模拟 API 403 回退成功、第二次检查跳过 API 的测试）；Rust 本轮未改动，CI 的 Rust 测试/fmt/clippy 通过。
- 发布：[v1.1.59](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.59) 完成。主分支 CI [50763975010](https://github.com/WuBarlynn/W-term/actions/runs/50763975010) 全绿；标签工作流 [50768398167](https://github.com/WuBarlynn/W-term/actions/runs/50768398167) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.59 192` 通过，IPA 版本 1.1.59 (192)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle/ELF/版本字符串核对通过。

## 1.1.58 顶部栏空白、AI Markdown、共享配置与 SQLCipher 对话历史同步（2026-12-21）

- 顶部栏与入口：移除 `sessionBar` 中 Windows 标题栏前 24 px `DragToMoveArea` 空白占位，并把聚焦、新建连接、后台终端、收藏等顶部按钮收紧为 32 px 紧凑约束；移除会话栏 `top-ai-button`，AI 仅保留终端工具栏 AI 按钮与右侧栏 AI 标签。
- AI Markdown：`AiAssistantPanel` 的 assistant 消息使用 `MarkdownBody`（`flutter_markdown_plus`）渲染标题、列表、代码、引用与链接，支持选中复制与 http/https 外链打开。
- AI 配置共享同步：`SyncedSettings.export()` 不再把 `ai` 塞进每个平台 profile；`NativeVaultSession._captureSettings` 将 `AiStore` 输出为独立 `ai` profile（兼容旧 Rust 客户端校验的信封结构），`_applySettings` 读取并导入 `AiStore`，通过 `aiConfigRevision` 刷新打开中的 AI 面板；默认配置在尚无共享记录时不写入，避免新设备首次同步冲突。
- AI 历史本地存储：新增 `lib/app/ai_history.dart`（`AiConversation` / `AiConversationMessage`、归一化裁剪、导出/导入/合并、8 分片同步编解码）；Rust `api::vault` 新增 `conversations` 记录类型与 `validate_conversations` 校验（最多 100 个会话、500 条消息、字段/体积限制），SQLCipher 备份自动包含该记录。
- AI 历史 UI：`AiAssistantPanel` 启动时加载历史并恢复最近会话；发送/回复完成/取消/报错/删除后持久化（流式不逐字写库）；新增 `ai-new-chat`、`ai-history-button` 与“更多操作”菜单（预览上下文、打开后台终端、清空当前对话）；历史对话框支持选择、删除、导出、导入；导出在桌面保存 JSON、移动端系统分享，导入按 ID 合并且保留较新版本。
- AI 历史同步与性能：`NativeVaultSession._captureSettings` 将会话按稳定哈希分片为 `ai-history-0..7` 兼容 profile 与平台/共享 AI 记录一起写入设置文档；`_applySettings` 合并结果写回 `conversations` 并递增 `aiHistoryRevision` 通知面板刷新；空历史/默认配置在新设备不写入共享记录。历史总量约 2 MiB、最多 80 会话、每会话 200 消息，字段按 Rust 校验字节上限安全截断。同步协议仍使用单个 AES-GCM 加密快照包（按记录三方合并、未变化跳过发布），以保留原子性、版本恢复和旧客户端兼容；分片与上限控制避免单条巨大记录和整包冲突。
- Rust 同步审阅：`review.rs` 将 `settings/ai` 标为“共享 AI 配置”、`ai-history-*` 标为“AI 对话历史”；新增共享 AI/历史 profile 兼容快照 capture/merge/apply 测试。
- 验证：Flutter 全量 **487 项**测试与 `flutter analyze` 通过（新增 `ai_history_test.dart` 6 项与 AI 面板 Markdown/历史交互测试）；Rust 库测试 **130 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；CI 的 Rust 测试/fmt/clippy 与测试通过。
- 发布：[v1.1.58](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.58) 完成。主分支 CI [50739924055](https://github.com/WuBarlynn/W-term/actions/runs/50739924055) 全绿；标签工作流 [50743444205](https://github.com/WuBarlynn/W-term/actions/runs/50743444205) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.58 191` 通过，IPA 版本 1.1.58 (191)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle/ELF/版本字符串核对通过。

## 1.1.57 AI 推理回传、tmux/后台终端与监控交互修复（2026-12-21）

- AI 助手：输入框通过焦点按键处理 Enter / 小键盘 Enter 直接发送，Shift+Enter 换行，输入法组合输入期间不误发送，移动端 `TextInputAction.send` 可用；移除执行命令结果气泡，AI 与手动后台执行只记录到后台终端，并在执行后提示/提供打开入口。`AiStreamAccumulator` 捕获 `reasoning_content`（兼容 `reasoning`），`AiService` 在带 `tool_calls` 的 assistant 消息中原样回传，并把历史 assistant 消息的 `reasoningContent` 带回请求，修复 DeepSeek thinking 模式 400；`userFacingError` 去除 `Bad state: ` 前缀。
- tmux：修复 `_list` 分隔符与 `parseTmuxSessions` 解析，识别真实制表符并兼容 `|` / 字面 `\t`；将 “no server running / no sessions” 等输出视为空状态；定时与操作后刷新改为静默，不再反复转圈隐藏列表；创建/重命名/结束输出错误检测；嵌入式面板支持注入 executor 测试。
- 后台终端：`BackgroundTerminal.unreadFor` / `markSeen` 记录每个连接未读数；`run` 累加未读，`clear` 与标记已读清零；`BackgroundTerminalPanel` 增加 `active`，仅活动时自动标记已读；Workspace 顶部按钮与侧栏标签改用未读数并监听未读变化。
- 系统监控：`SystemMonitorPanel` 移除首屏 `loading` 转圈，所有卡片立即显示；`_sample` 并行执行 `_sampleMetrics` / `_sampleProcesses` / `_sampleDocker`，各分区完成即 `setState` 更新并保留旧值，错误分项显示。实时占用图增加纵轴百分比、当前 CPU/内存百分比图例和鼠标悬停时间/CPU/内存百分比提示与垂直高亮；`NetworkCounters.ratesSinceList` / `NetworkRate` 提供结构化速率，网卡流量改为对齐表头与三列表格；`parseProcessUsage` 过滤 `ps` 自身，监控命令 `head -11` 保证仍可显示 10 条真实进程；旧 `SystemMonitorDialog` 进程输出同样过滤 `ps`。移除监控底部说明、旧监控对话框底部说明，精简后台终端/AI/tmux 说明文案。
- 侧栏悬浮拉手：`SidePanelFloatingToggle` 移除左侧边框装饰与凸出竖条，改为裁切圆角的干净悬浮拉手。
- 验证：Flutter 全量 **481 项**测试与 `flutter analyze` 通过（新增 `tmux_sessions_test.dart`、`system_monitor_panel_test.dart` 以及 AI reasoning/历史/Enter、后台终端未读、网卡结构化速率与 ps 过滤回归）；Rust 核心未改动，CI 的 Rust 测试/fmt/clippy 通过。
- 发布：[v1.1.57](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.57) 完成。主分支 CI [50719949866](https://github.com/WuBarlynn/W-term/actions/runs/50719949866) 全绿；标签工作流 [50722911621](https://github.com/WuBarlynn/W-term/actions/runs/50722911621) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.57 190` 通过，IPA 版本 1.1.57 (190)，APK 含 classes.dex 与 arm64-v8a/armeabi-v7a/x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle/ELF/版本字符串核对通过。

## 1.1.56 右侧统一侧栏、监控卡片、AI 后台终端与标签命名（2026-12-21）

- 右侧统一侧栏：新增 `RightSidebar` / `SidePanelState`（`lib/features/right_sidebar.dart`），`_TabView` 移除 44px 文件 rail 与白色占位，改为完整隐藏 + 右边缘悬浮拉手（`side-panel-floating-toggle`）与侧栏头部隐藏按钮；面板状态通过 Offstage 保留，宽屏可拖拽调宽（280–620），窄屏占满。
- 面板接入：文件面板保留原能力（收起即完全隐藏侧栏）；系统监控改为 `SystemMonitorPanel` 卡片（CPU/内存/负载/磁盘/SSH 延迟曲线、网卡流量、Top 进程复制/结束 PID、Docker 容器状态/CPU/内存与确认后重启/停止，5 秒刷新）；tmux 对话框支持嵌入式面板；AI 助手重构为 `AiAssistantPanel`；新增 `BackgroundTerminal` / `BackgroundTerminalPanel` 后台终端（独立 SSH 通道，不占标签页，顶部终端按钮打开查看/手动输入/清空）。
- AI：`AiProviderPreset` 新增 OpenAI / DeepSeek / 通义千问 / Moonshot / 智谱 / Gemini（OpenAI 兼容）/ SiliconFlow / OpenRouter / Ollama 预设；默认读取全部终端内容（可切换最近行数），发送前脱敏预览；新增 `isHighRiskCommand` / `aiCommandNeedsApproval`，高危命令在所有权限模式下强制弹出审批；AI 命令可在当前终端执行或在后台终端执行并显示结果。
- 标签与顶部按钮：`_tabTitle` 使用主机名称（自定义名优先），分屏显示“聚合窗口 · N 台主机”；顶部会话栏新增 AI 助手与后台终端按钮。
- 验证：Flutter 全量 **473 项**测试与 `flutter analyze` 通过（新增 `right_sidebar_test.dart`、`background_terminal_test.dart`、`ai_assistant_panel_test.dart`、监控解析、AI 审批/上下文/预设与终端按钮路由测试）；Rust 核心未改动，CI 的 Rust 测试/fmt/clippy 通过。
- 发布：[v1.1.56](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.56) 完成。主分支 CI [50713085372](https://github.com/WuBarlynn/W-term/actions/runs/50713085372) 全绿；标签工作流 [50715724073](https://github.com/WuBarlynn/W-term/actions/runs/50715724073) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.56 189` 通过，IPA 版本 1.1.56 (189)，APK 含 classes.dex 与三 ABI `libwterm_core.so`，Linux 两架构版本字符串核对通过。

## 1.1.55 同步浮窗贴紧与后台同步（2026-12-20）

- 浮窗锚定：`SyncStatusPopover` 接收同步按钮实际矩形（`anchorRect`），桌面端（宽 ≥640）左边缘对齐按钮、底部位于按钮上方 8 px，并限制在窗口内；手机/窄屏继续居中。工作区为当前同步按钮挂载 `_syncButtonAnchorKey`，折叠侧栏/移动抽屉切换时自动获取当前按钮位置。
- 后台同步：新增共享 `SyncRunState` / `_syncRunState` 与 `_watchSyncTask`；浮窗与设置不再阻塞关闭。点击立即同步/恢复后任务在 Workspace 后台执行，浮窗关闭后继续；同步中左下角同步按钮显示圆形进度与“正在后台同步…”提示，重新打开浮窗可查看进度、取消与上次结果。
- 结果反馈：后台同步完成或失败且浮窗与设置均未打开时显示简短 SnackBar，并提供“查看”按钮重新打开浮窗；设置内同步按钮显示“正在后台同步…”且关闭可用；`SyncDialog` 保留独立测试时的本地状态回退，并由 Workspace 注入后台任务与共享状态。
- 逻辑保持：同步期间仍在 finally 刷新主机/文件夹列表与状态；取消、冲突/待处理判断、自动同步单任务与窗口聚焦/恢复刷新保持 1.1.54 行为。
- 验证：Flutter 全量 **462 项**测试与 `flutter analyze` 通过（新增浮窗锚定坐标、关闭浮窗后台完成、关闭设置后台完成、后台取消与状态恢复测试）；Rust 核心未改动，CI 的 Rust 测试/fmt/clippy 通过。
- 发布：[v1.1.55](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.55) 完成。主分支 CI [50645876114](https://github.com/WuBarlynn/W-term/actions/runs/50645876114) 全绿；标签工作流 [50648400558](https://github.com/WuBarlynn/W-term/actions/runs/50648400558) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功。Release 共 9 个附件（macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`）；下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.55 188` 通过，IPA 版本 1.1.55 (188)，APK 含 classes.dex 与三 ABI `libwterm_core.so`。

## 1.1.54 GitHub 同步状态浮窗、设置收拢与单任务同步（2026-12-20）

- 同步入口：同步按钮从会话栏/窄屏“更多”菜单移至左下角设置按钮旁（宽侧栏、折叠侧栏 rail 与移动抽屉均显示），按状态显示云图标与提示点；会话栏不再包含同步按钮或同步菜单项；托盘“GitHub 同步”与自动同步冲突提示的“审阅”均打开状态浮窗。
- 浮动状态小弹窗：新增 `SyncStatusPopover`（`lib/features/sync_status_popover.dart`）：圆角渐变状态头部、状态图标/文案、仓库所有者/名称、分支、短版本、自动/手动同步标识、状态说明、操作结果与更新时间；按状态提供主操作（立即同步 / 恢复并完成同步 / 审阅冲突 / 打开同步设置）及次级操作（同步设置 / 版本历史）；同步中显示进度、阻止误关闭并支持取消；未配置 / 缺令牌 / 未初始化 / 未核验恢复码时引导到设置；点击弹窗外可关闭。
- 设置收拢：`设置 → 同步` 保留“GitHub 同步设置”与“自动同步”开关；`AppSettingsDialog` 新增 `initialSection`，浮窗可直接定位到同步分区；`SyncDialog` 重构为状态横幅与分区卡片（仓库与令牌 / 连接 / 同步空间 / 安全与维护 / 同步操作），保留全部恢复码、轮换、换钥、仅本机范围、冲突与历史操作；引导文案与同步搜索关键词同步更新。
- 同步逻辑：自动同步与手动同步共用 `_syncTask` 单飞任务，重复触发复用同一次结果；同步完成或发布失败留下待处理批次时都在 finally 刷新主机/文件夹列表与同步状态；窗口聚焦与应用恢复立即刷新同步状态；仅在已初始化且无待处理批次时读取冲突列表；浮窗状态与工作区徽标双向同步。
- 验证：Flutter 全量 **459 项**测试与 `flutter analyze` 通过（新增 `test/sync_status_popover_test.dart` 7 项与工作区同步按钮/弹窗/设置定位/折叠侧栏测试）；Rust 核心未改动，CI 的 Rust 测试/fmt/clippy 通过。真实 GitHub 双设备与各平台弹窗手感仍待真机验收。
- 发布：[v1.1.54](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.54) 完成。主分支 CI [50636272446](https://github.com/WuBarlynn/W-term/actions/runs/50636272446) 全绿（validate 含 macOS/iOS 模拟器预览、Windows、Android、Linux x64/arm64）；标签工作流 [50638762552](https://github.com/WuBarlynn/W-term/actions/runs/50638762552) 的 validate、windows、android、linux x64/arm64、apple-release、publish 全部成功，为首次在常规标签发布中包含 Linux 包。Release 共 9 个附件：macOS arm64/Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64/arm64 tar.gz 与 `SHA256SUMS.txt`；重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.54 187` 通过，IPA 版本 1.1.54 (187)，APK 含 classes.dex 与 arm64/armeabi-v7a/x86_64 的 libwterm_core.so，Linux 两架构 ELF 与 `1.1.54 (187)` 版本字符串核对通过。

## 1.1.53 Ubuntu Linux x64 / arm64 补充发布（2026-12-19）

- 新增 `linux/` Flutter GTK 桌面工程（Ubuntu 24.04）：标题栏使用系统/GTK 标题，原生 `dev.wterm/biometrics` 通道返回 `buildVersion`（源自 `pubspec.yaml`），注册 `desktop_multi_window` 新窗口插件回调；`linux/CMakeLists.txt` 安装捆绑原生资产与 AOT 库。
- Linux 功能对齐：`window_manager` 初始化与 Linux 独立终端窗口（创建、关闭、收回主窗口）、托盘与通知、`xdg-open` 打开本地文件/更新包、Linux 更新包按架构选择（`wterm-linux-<version>-<build>-x64/arm64.tar.gz`）、`wl-copy`/`xclip` 图片剪贴板、JetBrains Mono 终端字体回退、`wterm://connect` 启动参数；Linux 保留系统输入法（无自动切英文）与系统标题栏；全局显示快捷键仍不支持。新增 `deepLinkFromArguments` 与 Linux 资产选择测试，Flutter 全量 **451 项**通过。
- 构建与发布：新增 `.github/workflows/linux.yml`（可复用 `workflow_call` + 手动 `workflow_dispatch`，可选 `release_tag` 仅构建 Linux 并附加到已有 Release）；`build.yml` 增加 `linux` 调用并让 `publish` 校验/发布 Linux 包；新增 `scripts/package-linux.sh`，`scripts/verify-release-artifacts.sh` 在存在 Linux 包时校验 ELF 架构、版本字符串、bundle 结构并写入完整 `SHA256SUMS.txt`；`rust/rust-toolchain.toml` 增加 `x86_64-unknown-linux-gnu`、`aarch64-unknown-linux-gnu`。
- 主分支 CI [50468290308](https://github.com/WuBarlynn/W-term/actions/runs/50468290308) 全绿：validate（analyze、Rust、测试、macOS 与 iOS 模拟器预览）、Windows、Android、Linux x64、Linux arm64 全部成功。
- Linux 专用工作流 [50469253040](https://github.com/WuBarlynn/W-term/actions/runs/50469253040)（main 提交 `ee5c680`）：`Linux x64`、`Linux arm64`、`publish` 全部成功；仅下载已有 `v1.1.53` Release 附件，追加 `wterm-linux-1.1.53-186-x64.tar.gz`（30,972,620 bytes）与 `wterm-linux-1.1.53-186-arm64.tar.gz`（30,619,180 bytes）并更新 `SHA256SUMS.txt`，未重建或覆盖原有六项安装包。Release 现共 9 项附件；重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，原有六项校验值保持不变。
- Linux 运行时冒烟：arm64 包在 Ubuntu 24.04 arm64 Docker 容器（Xvfb + D-Bus）中 `ldd` 无缺失并保持运行 12 秒（Impeller OpenGL 初始化成功）；x64 包同结构与 `1.1.53 (186)` 版本字符串经 `file`/`grep` 校验。Ubuntu 实机交互（输入法、托盘、窗口管理器、通知）仍待验收。

## 1.1.53 侧栏展开状态、软换行复制与移除本地终端入口（2026-12-16）

- 侧栏文件夹状态：新增 `FolderExpansionState` 由 Workspace 持有并传给 `HostsPage`，折叠/重新展开侧栏或切换身份标签不再重建默认收起状态；仅在本次启动首次加载时默认全部收起，之后保留用户手动展开/收起与全部展开/收起结果（仍不跨进程持久化）。
- 软换行复制修复：xterm `Buffer.eraseLineFromCursor / eraseLineToCursor / eraseLine` 不再清除 `isWrapped`，避免 shell/readline 重绘（`\r\x1b[K` 等）后把同一条命令的续行误判为独立行；复制软换行命令不再在中间插入换行或被截断；新增跨分屏宽度 reflow 与 shell 重绘回归测试。
- 移除本地终端入口：删除主页“本地终端”按钮、设置页入口、托盘菜单项、`local-terminal` 快捷键及默认绑定与相关关键字/请求监听；保留内部 `TerminalSession.local` 代码以兼容既有布局数据。
- 验证：Flutter 全量 **449 项**、`flutter analyze` 通过；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 发布：[v1.1.53](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.53) 完成。主分支 CI [50030279509](https://github.com/WuBarlynn/W-term/actions/runs/50030279509) 全绿（validate 因 runner 容量两次取消后重跑通过）；标签工作流 [50039768939](https://github.com/WuBarlynn/W-term/actions/runs/50039768939) 的 validate、windows、android、apple-release、publish 全部成功。Release 含 6 个安装包与 `SHA256SUMS.txt` 共 7 个附件；下载后 SHA-256 全部校验通过，`scripts/verify-release-artifacts.sh 1.1.53 186` 通过，IPA 版本为 1.1.53 (186)，APK 含 classes.dex 与 arm64/armeabi-v7a/x86_64 的 libwterm_core.so。

## 1.1.52 Windows 回车重连/版本号与 macOS TSM 沙盒修复（2026-12-16）

- Windows 回车重连：硬件键盘模式（默认开启）下 `TerminalView` 在只读/断开状态仍保留 `CustomKeyboardListener` 焦点监听但不再插入字符，使 Enter / 小键盘 Enter 能触发 TerminalPane 的重连回调；macOS 原有行为保持不变。新增 Windows 平台硬件键盘模式测试。
- Windows 左下角版本号：原生 `dev.wterm/biometrics` 通道新增 `buildVersion`，返回 `FLUTTER_VERSION_MAJOR.MINOR.PATCH (BUILD)`，`AppVersionLabel` 在 Windows 侧栏与锁屏恢复显示 “W Term 1.1.52 (185)”。
- macOS 第三方输入法激活：确认 W Term 的 App Sandbox 会拒绝访问其他应用的 pid-local TSM 端口（`CFMessagePortCreatePerProcessRemote` 返回 nil），导致切回第三方输入法时仅视觉切换、IMK 控制器未激活、输入法菜单显示省略号；在全部 macOS entitlements 增加 `com.apple.security.temporary-exception.mach-lookup.local-name = [com.apple.tsm.portname]`，签名脚本校验该 entitlement 保留。沙盒夹具实测 TSM 返回 `reply error=0` 并成功切回微信输入法。
- 验证：Flutter 全量 **446 项**、`flutter analyze` 通过；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；macOS 本地 debug 构建通过。
- 发布：[v1.1.52](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.52) 完成。主分支 CI [49817513255](https://github.com/WuBarlynn/W-term/actions/runs/49817513255) 全绿；标签工作流 [49824998372](https://github.com/WuBarlynn/W-term/actions/runs/49824998372) validate、windows、android、apple-release 成功，publish 因 macOS runner 容量取消，按交接文档回退：下载成功任务产物本地组装，`scripts/verify-release-artifacts.sh 1.1.52 185` 通过，发布 7 个附件并下载复核 SHA-256、IPA 1.1.52 (185) 与 APK ABI/Rust 核心。

## 1.1.51 断线终端回车重连（2026-12-16）

- 终端断线（`ended`）且提供重连动作时，终端获得焦点后按 `Enter` 或小键盘 `Enter` 直接触发重新连接；带 Cmd/Ctrl/Alt/Shift 修饰键的组合不触发，避免误触。原工具栏刷新按钮和窗格菜单入口保留，提示更新为“重新连接（回车）”；本地终端与临时连接仍沿用既有提示。
- 验证：Flutter 全量 **445 项**、`flutter analyze` 通过（含断线终端 Enter/小键盘 Enter/Shift+Enter 测试）；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 发布：[v1.1.51](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.51) 完成。主分支 CI [49776442487](https://github.com/WuBarlynn/W-term/actions/runs/49776442487) 全绿；标签工作流 [49780983594](https://github.com/WuBarlynn/W-term/actions/runs/49780983594) 首次 Android 遇 Maven 429、apple-release 被容量取消，重跑后 validate、windows、android、apple-release、publish 全部成功。Release 含 6 个安装包与 `SHA256SUMS.txt` 共 7 个附件；下载后 SHA-256 全部校验通过，`scripts/verify-release-artifacts.sh 1.1.51 184` 通过，IPA 版本为 1.1.51 (184)，APK 含 classes.dex 与 arm64/armeabi-v7a/x86_64 的 libwterm_core.so。

## 1.1.50 tmux 适配、输入法激活与侧栏交互修复（2026-12-16）

- tmux：修正鼠标滚轮 SGR 编码（64/65，原为 68/69），支持鼠标按下/释放/拖拽/移动事件（1000/1002/1003 + 1006），修复 alt screen 滚动坐标与本地坐标换算；Ctrl+[ 发送 ESC 使 `Ctrl+B [` 正常进入 tmux 复制模式，保留 vi 模式按键与鼠标拖拽选择；支持 tmux OSC 52 写入系统剪贴板；鼠标上报期间按住 Shift 仍可本地选择/右键菜单。
- macOS 输入法：切回第三方输入法时通过 TSM 通知当前键盘焦点应用切换（私有无文档符号，失败回退 TIS），解决 macOS 26 上输入源图标已切回但 IMK controller 未激活、只能手动再切一次的问题；保留失焦恢复重试与手动切换保护。
- UI：右上角收藏图标与同步/聚焦/新建按钮垂直居中一致；聚焦模式“退出聚焦模式”控件下移到终端工具栏下方（top 42），不再遮挡工具栏按钮；左侧文件夹默认全部收起（未分类主机保持可见），标题栏新增全部展开/全部收起按钮。
- macOS 侧栏滚动：主机行悬停高亮改为行内局部状态，避免快速滚动触发整页重建；按 Flutter macOS 已知问题在窗口 first responder 切换时隐藏 `NSTextInsertionIndicator`，避免聚焦输入框时 trackpad 滚动出现严重卡顿/假死。
- 验证：Flutter 全量 **444 项**、`flutter analyze` 通过；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；macOS 本地 debug 构建通过。
- 发布：[v1.1.50](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.50) 完成。主分支 CI [49759927196](https://github.com/WuBarlynn/W-term/actions/runs/49759927196) 全绿（Android 因 Maven Central 429 限流重跑通过）；标签工作流 [49768224328](https://github.com/WuBarlynn/W-term/actions/runs/49768224328) 的 validate、windows、android、apple-release 成功，publish 因 macOS runner 容量取消，按交接文档回退：下载成功任务产物本地组装，`scripts/verify-release-artifacts.sh 1.1.50 183` 通过，发布 7 个附件（含 `SHA256SUMS.txt`），下载后 SHA-256 全部校验通过，IPA 版本 1.1.50 (183)，APK 含 classes.dex 与 arm64/armeabi-v7a/x86_64 的 libwterm_core.so。

## 1.1.49 macOS 失焦恢复重试与 Windows 自动切英文（2026-12-16）

- macOS 输入法：复现确认 `TISSelectInputSource` 在 `NSWindowDidResignKey` 时调用返回成功，但目标应用激活后系统会再次套用其记住的输入源覆盖恢复结果；现在恢复后由原生层在 0.05/0.15/0.35 秒复核（仅当应用仍未激活且当前仍为本次自动选中的 ASCII 输入源时重新选择原输入法），并取消过期的重试；若原输入法本身已是 ASCII 则不切换。手动切换输入法的保护保持。
- Windows 输入法：`dev.wterm/biometrics` 通道新增原生 `setAsciiInput` 处理，聚焦终端时通过 Win32 `ActivateKeyboardLayout` 切换到已安装的英文布局（无英文布局时临时加载美式英语 00000409，恢复后卸载）；终端失焦、窗口失去激活或销毁时恢复原布局；手动切换布局时失焦恢复不会覆盖；设置页“终端自动切英文输入”在 macOS 与 Windows 均显示，Windows 说明为英文键盘布局。真机 Windows 输入法切换仍需实体设备确认。
- 验证：Flutter 全量 **439 项**、`flutter analyze` 通过；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；macOS 本地 debug 构建与主分支 Windows 构建验证原生代码。
- 发布：[v1.1.49](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.49) 完成。主分支 CI [49720424672](https://github.com/WuBarlynn/W-term/actions/runs/49720424672) 全绿；标签工作流 [49725449348](https://github.com/WuBarlynn/W-term/actions/runs/49725449348) 的 validate、windows、android、apple-release、publish 全部成功。Release 含 6 个安装包与 `SHA256SUMS.txt` 共 7 个附件；下载后 SHA-256 全部校验通过，`scripts/verify-release-artifacts.sh 1.1.49 182` 通过，IPA 版本为 1.1.49 (182)，APK 含 classes.dex、arm64/armeabi-v7a/x86_64 与 libwterm_core.so。

## 1.1.48 顶部手动聚焦模式按钮、输入法恢复与平台独立设置（2026-12-16）

- B2 补充：会话栏在窄屏与宽屏均新增“进入聚焦模式”按钮（全屏图标），点击隐藏侧栏与会话栏进入纯终端聚焦模式；聚焦模式右上角退出控件文案改为“退出聚焦模式”，退出后恢复原布局，F11 快捷键与设置入口保持不变。
- macOS 输入法：原生层监听应用失活、窗口失焦与即将退出，在切换到其他应用时恢复进入终端前的输入法；应用重新激活且终端仍聚焦时再按设置切回 ASCII；若用户在终端聚焦期间手动切换输入法，失焦恢复不会覆盖手动选择。设置说明同步更新；真机输入法行为仍需人工确认。
- GitHub 同步设置按平台拆分：本地 `settings` 文档升级为 `version:2 profiles`（macos/windows/ios/android/linux），同步快照按平台生成独立设置记录；不同平台修改应用设置不再互相冲突，旧版 `app` 设置记录保留并作为旧库回退；冲突审阅摘要标注平台。
- 验证：Flutter 全量 **438 项**、`flutter analyze` 通过；Rust 库测试 **128 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；macOS 原生编译由本地 debug 构建与主分支/标签构建验证。
- 发布：[v1.1.48](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.48) 完成。主分支 CI [49708744265](https://github.com/WuBarlynn/W-term/actions/runs/49708744265) 全绿；标签工作流 [49712781177](https://github.com/WuBarlynn/W-term/actions/runs/49712781177) 的 validate、windows、android、apple-release、publish 全部成功。Release 含 6 个安装包与 `SHA256SUMS.txt` 共 7 个附件；下载后 SHA-256 全部校验通过，`scripts/verify-release-artifacts.sh 1.1.48 181` 通过，IPA 版本为 1.1.48 (181)，APK 含 classes.dex、arm64/armeabi-v7a 与 libwterm_core.so。

## 1.1.47 保存入口文案与活动临时目录保护（2026-12-15）

- A1：保存连接表单在输入密码/私钥后按钮明确显示“保存并连接”，并说明凭据会在连接前写入本机、连接失败时已保存配置仍保留；密码清空或切回临时交互时恢复“连接”。仍不改变临时连接零持久化语义。
- C2：启动临时目录清理改为检查目录内最新文件修改时间，避免长时间仍在写入的 `wterm-upload-*` 等任务目录因目录本身时间较旧而被误删。
- 验证：Flutter 全量 **436 项**、`flutter analyze` 通过；Rust 库测试 **127 通过 / 20 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49530190054）的 android、windows、apple-release 成功；validate 因托管 macOS runner 容量取消、publish 跳过，按交付文档 5.2 回退流程使用本次 CI 产物本地运行 `scripts/verify-release-artifacts.sh` 后手动发布。Release v1.1.47 含六项附件与 SHA256SUMS（共 7 个附件），已重新下载并 `shasum -a 256 -c` 校验通过；IPA 版本核对为 1.1.47 (180)，APK 含 classes.dex、三种 ABI 的 `libwterm_core.so` 与 1.1.47 版本字符串，APK 签名由 Android CI 校验。

## 1.1.46 最近使用主机、终端尾帧夹具与验收记录（2026-12-15）

- B1 第二步：本机加密保存最近成功连接的已保存 hostId 与时间戳（最多 8 条、首页显示最近 5 条），成功连接后记录，去重保序；临时连接、失败连接和未保存主机不记录；首页显示“最近使用”并可清除记录，加载主机时自动清理失效引用；记录不进入加密同步载荷。
- A2/C1 收尾：批量连接前展示主机名与端点清单（长列表可滚动），确认后执行前再次读取存储，若端点/清单变化则重新展示确认而不沿用旧确认；传输重试端点键加入身份 ID 与跳板路线。
- C4：将终端输出泵送逻辑提取为可测试函数 `pump_terminal_output`；新增单元测试验证正常 EOF 先排空已排队帧（含拆分 UTF-8 字节）再关闭、主动停止仍优先于读取队列；新增回环 SSH 夹具命令 `tail-eof` 与忽略测试验证真实远端 EOF 尾帧到达且不触发快速停止。
- D2：新增 `docs/PERFORMANCE_NOTES.md` 记录文件筛选缓存、会话索引复用、同步摘要去重与三组本地终端搜索/高亮微基准（中位数）；明确端到端真机帧耗时实验未执行。
- D3：新增 `docs/DEVICE_ACCEPTANCE.md`，按交接文档列出 macOS/Windows/iPhone/iPad/Android/隔离弱网矩阵；当前环境无真机，所有真机行诚实标记为“未执行（环境受限）”，并列出自动化替代证据。
- 验证：Flutter 全量 **435 项**、`flutter analyze` 通过；Rust 库测试 **127 通过 / 20 忽略**；隔离核心夹具 **20 项通过**（含新增 `fixture_normal_eof_drains_tail_frames_without_fast_stop`）；`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49515640254）的 validate、windows、android、apple-release 成功；apple-release 首次因托管 macOS runner 容量取消后按文档 5.2 重跑成功；publish 因 macOS runner 长时间排队，按文档 5.2 回退流程使用本次 CI 产物本地运行 `scripts/verify-release-artifacts.sh` 后手动发布。Release v1.1.46 含六项附件与 SHA256SUMS（共 7 个附件），已重新下载并 `shasum -a 256 -c` 校验通过；IPA 版本核对为 1.1.46 (179)，APK 含 classes.dex、三种 ABI 的 `libwterm_core.so` 与 1.1.46 版本字符串，APK 签名由 Android CI 校验。

## 1.1.45 优化交接批次 A1–C6 与 D1–D2 收尾（2026-12-15）

- A1/A2/A3/A5：临时连接不保存主机/凭据并显式区分保存意图；主机可见树顺序用于 Shift 选择、批量连接与筛选裁剪，窄侧栏批量栏收纳为“连接 / 更多 / 清除”；收藏、Wiki、删除改为 Rust 单事务按 ID 局部更新；文件夹移动校验来源/目标子树并原子更新；整表导入改用快照条件写入；取消上传/下载/单下载互不影响，冲突选择中取消不再继续上传。
- A4/B2：shell 钩子、ZMODEM、片段、固定命令与 AI 命令走会话专属发送路径；广播绑定标签/会话快照，人数含当前会话，紧凑工具栏可直接停止；会话栏在窄宽度收纳收藏/同步入口；活动标签增加上沿标记和断线提示；传输失败后保留可重试入口，运行中显示项数与当前文件进度；同步徽标不变时不重建。
- B1/B3/B4/B5：首页展示已保存主机、收藏优先及加载/错误重试状态；文件导航、跟随、历史、搜索与选区按连接实例持有，带请求序号丢弃迟到回包，手动导航固定跟随；多选只操作当前可见且可下载项目，筛选/隐藏/刷新自动裁剪；分屏叶节点按自身会话决定 SFTP 能力，修复递归目录回调缺失、根路径清空、文件快捷键切换与聚焦模式临时展开。
- C1/C2/C3/C4/C5/C6：传输重试冻结主机、端口与用户名端点键；弹窗实时重算重试资格；弹窗/失败入口显示阶段进度；文件夹作用域成功/取消后释放，临时清理覆盖 `wterm-upload-`，ZIP 取消按取消处理；同步状态统一收敛并阻止冲突/待处理下的自动同步；发布失败后回导已合并设置避免旧界面覆盖，重复冲突快照复用审阅 ID；Rust 正常 EOF 排空尾队列，主动断开仍快速停止；设置页支持标题/说明/同义词搜索；修复独立 `~` 提示符解析并移除重复高亮菜单。
- D1/D2：提取会话级文件导航状态与新同步状态计算模块，缓存文件筛选/排序结果，避免分屏树重复构建会话索引和定时刷新无效重建。
- 验证：Flutter 全量 **432 项**、`flutter analyze` 通过；Rust 库测试 **125 通过 / 19 忽略**，`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过；主分支三端构建两次成功（运行 49489704538、49493150445）。真机验收矩阵与截图仍待执行。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49503640621）的 validate、windows、android、apple-release 全部成功；publish 因托管 macOS runner 长时间排队，按交付文档 5.2 回退流程使用本次 CI 产物本地运行 `scripts/verify-release-artifacts.sh` 后发布。Release v1.1.45 含六项附件与 SHA256SUMS（共 7 个附件），已重新下载并 `shasum -a 256 -c` 校验通过；IPA 版本核对为 1.1.45 (178)，APK 含 classes.dex、三种 ABI 的 `libwterm_core.so` 与 1.1.45 版本字符串，APK 签名由 Android CI 校验。

## 1.1.44 文件面板默认跟随终端目录（2026-12-15）

- 文件面板 `follow` 默认改为开启：终端目录（OSC 7 或提示符解析）变化时自动跳转；面板顶部按钮可关闭跟随以手动浏览。
- 跟随更新改用 `showDirectory` 排队，加载中不丢目录变化。
- 验证：Flutter 全量 **413 项**、`flutter analyze` 通过。Rust 本轮未改动。默认跟随与手动浏览的交互手感仍需真机验收。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49464885832）成功；Release v1.1.44 含六项附件与 SHA256SUMS，已下载复核；IPA 版本核对为 1.1.44 (177)，APK 版本字符串 1.1.44 (177)，APK 签名由 Android CI 校验。

## 1.1.43 提示符目录跟随（2026-12-15）

- 文件面板在未收到 OSC 7 时被动解析光标所在提示符（`user@host:/path#/$`、`~/path$`、`[user@host /path]$`）；提示符稳定 350 ms 后更新目录，不向终端发送命令或提示。
- `~` 路径通过独立 SSH 通道静默 `pwd` 解析主目录；解析失败或提示符只显示目录名时不猜测。OSC 7 一旦上报即为权威来源。
- 验证：Flutter 全量 **413 项**、`flutter analyze` 通过；新增提示符/主目录解析测试。Rust 本轮未改动。不同发行版 PS1 与真实会话跟随仍需验收；默认跟随后续在 1.1.44 开启。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49459414226）成功；Release v1.1.43 含六项附件与 SHA256SUMS（7 个附件）。

## 1.1.42 移除自动目录上报注入（2026-12-15）

- 撤销 1.1.39/40 在打开文件面板时自动发送 shell 探测与 OSC 7 钩子的行为，避免终端出现 `printf`/`PROMPT_COMMAND` 命令回显及重复注入。
- 移除自动 popup 提示与文件面板“终端未上报当前目录/启用目录上报”提示条；不再显示截图中的“已启用终端目录上报”提示。
- 保留终端主动 OSC 7 上报时的当前目录初始化和晚到目录跟随；需要时仍可在终端菜单手动启用目录上报。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。手动目录上报与文件面板跟随仍需真机验收。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49448563176）成功；Release v1.1.42 含六项附件与 SHA256SUMS（7 个附件）。

## 1.1.41 合并批次：解码回退、独立窗口与目录上报提示（2026-12-11）

- 平台解码器不可用（Windows/Linux、旧 Android 等）时，终端路径预览与文件面板不再只报错，改为桌面 `open`/`explorer` 或移动端系统分享原文件。
- 外部打开/分享的临时目录保留 15 分钟供读取后清理；分享取消立即清理；系统级媒体预览临时文件也延迟清理。
- Windows 独立终端窗口的标题区域可拖动，右侧新增最小化/最大化/关闭按钮；关闭前先隐藏窗口，再清理会话，避免等待 SSH 断开。
- 文件面板在终端未上报目录时显示提示条与“启用目录上报”按钮，可手动重试；自动探测仍跳过全屏交互程序。
- 标签与主机双击判定统一为系统 300 ms；单击和拖动行为不变。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。系统应用回退、Windows 独立窗口与提示条交互仍需真机验收。
- 发布：标签工作流（https://github.com/WuBarlynn/W-term/actions/runs/49325655449）的 validate、Android、Windows、Apple release 均成功；GitHub 托管 macOS runner 多次取消排队中的 publish，改用本次 CI 产物按同一 `verify-release-artifacts.sh` 本地校验后发布。Release v1.1.41 含六项附件与 SHA256SUMS，已下载复核；IPA 版本核对为 1.1.41 (174)，APK 含 1.1.41 (174) 版本字符串，APK 签名由 Android CI 校验。

## 1.1.39 文件面板自动目录上报（2026-12-11）

- 1.1.38 只在终端已上报 OSC 7 时使用当前目录；本次在首次打开文件面板且目录未知时，自动探测 bash/zsh/fish 并注入会话级目录上报，随后文件面板跟随当前目录。
- 目录变化通过 `currentDirectoryNotifier` 更新文件面板，不再依赖工作区重建；晚到目录会让尚未手动导航的面板跳转。
- 自动探测跳过全屏交互程序、每会话仅一次；识别失败提示手动启用，不影响原有文件操作。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。真实 bash/zsh/fish 探测与提示符行为仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/49298327338）成功；标签构建的 publish 首次被取消，重跑后通过；Release v1.1.39 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.39 (172)，APK 签名指纹由 CI apksigner 校验。

## 1.1.38 文件面板默认当前目录（2026-12-11）

- 文件面板首次打开改为加载终端 OSC 7 当前目录；当前目录读取失败且尚无列表时回退远端主目录。
- 文件面板已打开过时，重新打开若终端目录已变化则自动跳转；手动导航后关闭再打开同样回到终端目录。
- 文件面板内手动路径切换、上传/下载、搜索与目录跟随开关不变；未上报目录时仍打开主目录。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。真实 SSH 的 OSC 7 上报与回退仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/49255798692）成功；Release v1.1.38 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.38 (171)，APK 签名指纹由 CI apksigner 校验。

## 1.1.37 Windows 关闭按钮卡顿修复（2026-12-11）

- Windows 自定义关闭按钮不再走 `windowManager.close` 的 `WM_CLOSE → preventClose → Dart` 往返，直接调用退出确认；避免原生关闭事件约 3 秒卡顿。
- 确认退出后 Windows 先隐藏窗口再销毁，避免引擎/会话清理延迟可见；布局保存在隐藏前完成，失败时窗口保留。
- Windows 标签栏空白双击现在与侧栏顶部一致，使用系统 300 ms 判定最大化/还原；拖动需移动超过 4 px 才启动，单击不进入拖动循环。
- 退出选项、直接 `destroy` 与 Alt+F4/系统关闭路径保持不变。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。Windows 真机响应与各关闭路径仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/49215715946）成功；Release v1.1.37 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.37 (170)，APK 签名指纹由 CI apksigner 校验。

## 1.1.36 Windows 窗口拖动修复（2026-12-11）

- Windows 隐藏原生标题栏后，标签栏空白区域、左侧栏顶部与折叠侧栏顶部新增拖动入口；标签/关闭按钮仍优先响应自身点击。
- 保留原有 24 px 拖动区、最小化/最大化/关闭按钮和窗口状态监听。
- Linux 无当前交付窗口工程；自行生成 Linux 工程时保留系统标题栏，拖动由系统处理。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过。Rust 本轮未改动。Windows 真机拖动、最大化/还原、触控板与多显示器仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/49074882652）成功；Release v1.1.36 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.36 (169)，APK 签名指纹由 CI apksigner 校验。

## 1.1.35 AVIF/HEIC 内嵌预览（2026-12-11）

- 新增 `dev.wterm/image` 原生通道：macOS/iOS 用 ImageIO，Android 用 BitmapFactory，将 AVIF/HEIC/HEIF 解码并缩放到最长边 4096，输出 PNG；Android AVIF 需 API 31+。
- 终端路径预览与文件面板图片预览接入该通道，源图与转换 PNG 均限制 50 MB，复用现有缩放/旋转/保存/分享对话框；临时目录预览后清理。
- 无法解码时提示下载后用系统应用打开；Windows/Linux 无解码器时走该提示。
- 验证：Flutter 全量 **410 项**、`flutter analyze` 通过；macOS Debug 与 iOS 模拟器本地构建通过。真实 AVIF/HEIC 样本、方向/色彩与旧 Android 回退仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48805414142）成功；标签构建首次 Apple 任务被 runner 取消，重跑后 apple-release 与 publish 均通过；Release v1.1.35 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.35 (168)，APK 签名指纹由 CI apksigner 校验。

## 1.1.34 非活动标签降载与分屏分割线（2026-12-11）

- 非活动标签的终端光标停止每 500 ms 闪烁重绘；切回后恢复。
- 非活动标签暂停每 10 秒状态采样、机器信息加载和会话信息 30 秒重绘；激活时立即补采一次延迟/CPU/内存/负载/磁盘。
- 状态采样返回时若标签已切走，不再更新隐藏界面。
- 分屏分割线 8 px 拖动命中区改用终端主题背景填充，静态线为终端前景色 14% 的 1 px，悬停/拖动为 36% 的 2 px；纯黑终端不再出现白条，并随皮肤/配色实时更新。
- 验证：Flutter 全量 **407 项**、`flutter analyze` 通过。Rust 本轮未改动。实际 CPU/GPU 占用、切回刷新与各主题下线宽/对比度仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48755977139）成功，apple-release 与 publish 均执行；Release v1.1.34 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.34 (167)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.34 (167) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.33 标签与主机单击延迟修复（2026-12-11）

- 标签此前同时绑定单击与双击，Flutter 会等待约 300 ms 双击判定后才触发切换；现改为单击立即切换，双击重命名在同一处理内以 350 ms 手动判定。
- 左侧主机列表同样处理：单击立即选中，350 ms 内再次点击同一主机才连接；Shift/Ctrl 多选、右键菜单和批量连接不变。
- 点击已选中的标签不触发整页重建；标签定位与布局保存行为不变。
- 验证：Flutter 全量 **407 项**、`flutter analyze` 通过。Rust 本轮未改动。多标签/主机单击与双击手感仍需真机验收；若大分屏仍慢，需进一步分析 IndexedStack/终端重建。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48747296186）成功，apple-release 与 publish 均执行；Release v1.1.33 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.33 (166)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.33 (166) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.32 远端动态补全（2026-12-11）

- 新增默认关闭的“远端动态补全”：Git 分支操作与 Docker 容器操作在静态/历史补全之外显示远端名称；设置随加密设置同步。
- Git 使用 `git -C` 加终端 OSC 7 目录并安全转义；目录未知时不查询。分支/容器命令均为固定只读查询，用户输入只做本地前缀过滤。
- 每个终端同时最多一个查询，成功或失败缓存 30 秒；断线、超时或工具不存在时静默回退。关闭命令补全时动态开关不可用。
- 验证：Flutter 全量 **407 项**、`flutter analyze` 通过；新增动态查询解析、拒绝规则、目录转义与设置持久化测试。Rust 本轮未改动。真实 Git/容器环境、慢响应与断线回退仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48734679447）成功；Release v1.1.32 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.32 (165)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.32 (165) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.31 导入取消界面与 ZMODEM 文件名（2026-12-10）

- 修复 Android 文件夹导入完成后的按钮重叠：扫描阶段只显示“取消扫描”，不再保留已失效的“取消导入”。
- ZMODEM 接收文件名统一清洗：控制字符与 Windows 非法字符替换为下划线，处理末尾点/空格、空名与 `.`/`..` 回退，限制 120 字符并保留短扩展名；只影响本地缓存名。
- 验证：Flutter 全量 **403 项**、`flutter analyze` 通过；新增本地文件名校验测试。Rust 本轮未改动。真实 ZMODEM 特殊文件名与取消按钮状态仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48731278416）成功；Release v1.1.31 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.31 (164)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.31 (164) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.30 Android 文件夹导入取消（2026-12-10）

- Android 经系统目录选择器导入文件夹时新增“取消导入”：原生复制在下一个文件或 64 KB 分块边界检查取消标记，停止后删除已写入的缓存目录。
- 取消返回 `folder_cancelled`，Dart 显示“已取消文件夹导入”，不会启动扫描或上传；再次导入会清除取消标记。iOS 与桌面不显示该按钮，原有扫描取消保持可用。
- 验证：Flutter 全量 **400 项**、`flutter analyze` 通过；新增原生取消通道测试。Rust 本轮未改动。真实 SAF 目录的取消响应、清理和再次导入仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48722449531）成功；Release v1.1.30 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.30 (163)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.30 (163) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.29 分享临时文件延迟清理（2026-12-10）

- 分享成功的临时文件保留 15 分钟供接收应用读取，再自动删除；分享取消或未选择接收应用时立即清理。覆盖移动端批量文件/ZIP、单文件下载、ZMODEM、保险库备份、加密私钥和终端分享图片。
- 终端分享生成的临时 PNG/TXT 此前不会清理；分享成功改为延迟清理，桌面另存后立即删除临时副本。
- 启动清扫新增批量、下载、ZMODEM、分享、备份和私钥导出前缀，仅删除超过 24 小时的残留。
- 验证：Flutter 全量 **399 项**、`flutter analyze` 通过；新增延迟清理测试。Rust 本轮未改动。真实分享面板读取时序与启动清扫仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48714819017）成功；Release v1.1.29 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.29 (162)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.29 (162) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.28 终端目录路径跳转（2026-12-10）

- 终端 Cmd/Ctrl+点击目录路径不再按文件下载：识别为目录后打开文件面板并跳转到该路径；右键“预览文件”对目录选择同样适用。
- 非活动分屏会先切换到对应会话再打开其文件面板；本地终端分屏仍不执行远程目录跳转。文件面板忙碌时（加载或传输），跳转目标会排队，待空闲后执行。
- 路径末尾斜杠先移除，避免远程列目录因重复分隔符失败。
- 验证：Flutter 全量 **398 项**、`flutter analyze` 通过。Rust 本轮未改动。真实 SSH 会话中的目录识别、跨分屏跳转与忙碌排队仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48703545617）成功；Release v1.1.28 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.28 (161)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.28 (161) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.27 桌面文件夹选择与分享进度（2026-12-10）

- Windows / Linux 文件面板新增“上传文件夹”菜单，使用系统目录选择器直接读取本地目录；此前桌面仅支持拖拽。macOS、iOS、Android 入口保持原样。
- 修复 Windows 反斜杠路径扫描：顶层文件夹名与上传相对路径统一按 POSIX 形式生成，不再把整段本地路径带入远端目录名；磁盘根目录明确拒绝。
- 移动端批量分享补充进度：单文件下载显示百分比与已传输/总大小，ZIP 打包显示百分比；文件夹下载继续显示当前文件与完成数量。取消逻辑、1 万项上限与临时文件清理不变。
- 验证：Flutter 全量 **398 项**、`flutter analyze` 通过；新增 Windows/POSIX 基名、嵌套上传路径与 ZIP 进度回调测试。Rust 本轮未改动。Windows/Linux 选择器与移动端进度仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48695827361）成功；Release v1.1.27 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.27 (160)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.27 (160) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.26 移动端文件夹批量分享（2026-12-10）

- iOS / Android 批量下载选择中包含文件夹时，先递归下载到临时目录，再将文件、子目录与空目录打包为单个 ZIP，交给系统分享面板；仅选择文件时仍直接分享原文件，不额外压缩。
- 新增“取消分享”：可中断当前文件传输或 ZIP 打包；取消后删除临时下载与半成品压缩包。文件数量沿用 1 万项保护，超出提示分批下载。
- ZIP 使用流式写入，保留目录结构和空目录；临时目录在分享流程结束后统一清理。
- 验证：Flutter 全量 **396 项**、`flutter analyze` 通过；新增 ZIP 目录结构与取消清理测试。Rust 本轮未改动。真实移动设备上的大目录下载、分享落地与临时文件清理仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48530615547）成功；Release v1.1.26 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.26 (159)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.26 (159) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.25 Android 文件夹上传修复（2026-12-10）

- 修复 Android 文件夹上传：`getDirectoryPath()` 只返回路径，未保留 SAF 持久授权，直接扫描会因 EACCES 失败。改为原生 `ACTION_OPEN_DOCUMENT_TREE` 选择目录，并在后台把目录复制到应用缓存，再进入现有扫描、隐藏项筛选、重命名预览与上传队列。
- Android 上传菜单恢复“上传文件夹”入口；终端路径打开系统级文件改走系统分享面板，修复下载后无动作的问题。
- 原生复制与上传计划限制对齐：最多 2000 项、32 层、4 GB，文件复制前保留至少 64 MB 可用空间；超限时整体失败并提示分批上传，不产生部分上传。
- 缓存生命周期：上传结束、取消或预览阶段退出时释放临时副本；应用启动时清理超过 24 小时的残留导入目录。iOS 继续使用安全作用域，桌面继续读取本地路径。
- 验证：Flutter 全量 **394 项**、`flutter analyze` 通过；新增移动端原生目录访问与上传入口判定测试。Rust 本轮未改动。Android 真实 SAF 目录（本地与第三方云盘）的复制速度、超限提示和取消后清理仍需真机验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48518772496）成功；Release v1.1.25 含 macOS arm64/Intel DMG、未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.25 (158)，APK 含 classes.dex、三种 ABI 的 Rust 核心库与 1.1.25 (158) 版本字符串，APK 签名指纹由 CI apksigner 校验。

## 1.1.24 SVG 内嵌预览（2026-12-10）

- 文件面板和终端路径预览新增 SVG 内嵌渲染：沿用图片预览的缩放、左右旋转、保存/分享；使用 flutter_svg 本地解析，不依赖外部解码服务。
- SVG 单独限制 10 MB，其他图片仍为 50 MB；文件面板与终端路径入口共用同一上限，超限时提示先下载或使用系统应用打开。
- AVIF 仍未内嵌，继续通过系统应用或系统分享打开；预览确认阈值与格式上限保持不变。
- 新增 SVG 扩展名识别与上限测试；Flutter 全量 **392 项**、`flutter analyze` 通过。SVG 在真实设备上的性能与异常文件兼容性仍需验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48494230751）成功；Release v1.1.24 含 macOS arm64/Intel DMG、重新构建的未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.24 (157)。
## 1.1.23 Android 文件导出修复（2026-12-10）

- 修复 Android 上 `file_selector` 没有 `getSaveLocation` 导致单文件下载、批量文件下载、ZMODEM 接收、保险库加密备份导出和加密私钥导出直接失败的问题。
- 新增统一导出策略：iOS/Android 使用系统分享/保存面板，macOS/Windows/Linux 保留保存对话框；桌面传输队列、取消和进度行为不变。
- Android 多选下载支持一次分享多个文件；包含文件夹时明确提示移动端暂不支持批量文件夹分享，不再尝试写入不受支持的目录。
- 验证：Flutter 全量 **392 项**、`flutter analyze` 通过；新增移动端/桌面端导出策略测试。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48484602969）成功；Release v1.1.23 含 macOS arm64/Intel DMG、iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA/APK 版本核对为 1.1.23 (156)，APK 含 dex 与三种 ABI 的 Rust 核心库。Android 分享面板与真实文件落地仍需真机验收。
## 1.1.22 Android 应用内更新与隐私遮罩（2026-12-10）

- Android 接入应用内更新：发现 GitHub Release 新版本后下载通用 APK，沿用 SHA256SUMS 校验，再交给系统 Package Installer；原生侧校验包名、目标版本必须更高，并使用 FileProvider 只暴露缓存 updates 目录。首次安装需在系统设置允许 W Term 安装未知应用，原生会直接打开对应设置页。固定签名使 1.1.21 及以后可直接覆盖升级。
- Android 解锁后的保险库加入应用切换隐私遮罩：应用进入 inactive/hidden/paused 时覆盖内容，返回前台清除；生物识别系统面板期间不触发遮罩，避免解锁完成后残留。
- iOS 仍隐藏应用内更新入口，使用签名渠道重装；Android 更新入口与自动检查复用同一 GitHub Release 流程。
- 验证：Flutter 全量 **390 项**、`flutter analyze` 通过；新增 Android 更新资产选择与隐私遮罩测试。Rust 未改动。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48473361170）成功；Release v1.1.22 含 macOS arm64/Intel DMG、重新构建的未签名 iOS IPA、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验；IPA 版本核对为 1.1.22 (155)，APK 签名指纹由 CI apksigner 校验。真实 Android 安装器与覆盖升级仍需真机验收。
## 1.1.21 Android 生物识别、原生抽屉与固定签名（2026-12-10）

- Android 快速解锁接入系统 BiometricPrompt：MainActivity 改为 FlutterFragmentActivity，统一支持各厂商指纹、面部和虹膜；启用与读取前必须通过系统生物识别，凭证由 Android Keystore AES-256-GCM 加密，关闭或凭证失效时同时清除密文和密钥。设备未录入生物识别时保持主密码解锁。
- 快速解锁 Dart 层在 Android 复用 `quickUnlockEnabled/Enroll/Read/Disable` 原生通道；解锁页、保险库设置和 Android 构建版本标签同步支持。
- 手机侧栏恢复 `Scaffold.drawer`：重新获得原生滑入/滑出动画、遮罩点击关闭、屏幕边缘滑动和系统返回键行为；抽屉使用不透明背景与完整 292 px 宽度，修复 Android 只出现遮罩、看不到面板的问题。新增边缘滑动回归测试。
- APK 固定签名：改用仓库外的长期 release keystore，GitHub Actions 通过 Secrets 注入，只有标签发布强制要求 release 签名；CI 用 apksigner 校验证书 SHA-256 指纹，后续版本签名保持一致。
- 由于 1.1.20 及更早 APK 使用一次性 CI debug 密钥，1.1.21 首次从旧版升级会提示签名不一致；需先导出加密备份，再卸载旧版并安装 1.1.21。之后各版本可直接覆盖更新，签名不再变化。
- 验证：Flutter 全量 **389 项**、`flutter analyze` 通过；Rust 本轮未改动。Android 生物识别、抽屉手感和固定签名仍需真机安装升级验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48457642403）成功；Release v1.1.21 含重新构建的未签名 iOS IPA、macOS arm64/Intel DMG、Windows 安装包与便携 ZIP、固定签名 Android APK，六项附件与 SHA256SUMS 已下载校验，APK 由 CI apksigner 核对固定证书 SHA-256，并包含 classes.dex 与三种 ABI 的 Rust 核心库。
## 1.1.20 关闭确认与 Android 侧栏（2026-12-09）

- macOS 红色关闭按钮不再走无标题窗口的 `performClose` 默认路径：改为通过 `dev.wterm/window` 的 `requestClose` 通知 Dart，与 Cmd+W、菜单关闭共用同一确认流程；无会话时直接退出，存在会话时窗口保持可见并弹出确认，避免此前系统提示音且不关闭。
- Android/iOS 竖屏侧栏改回自绘覆盖层：292 px 以内的实体面板加上右侧遮罩，不再依赖 `Scaffold.drawer`；点击遮罩、系统返回键、面板关闭按钮均可收起。选择主机、打开设置/片段/保险库锁定等操作先收起侧栏，设置对话框立即打开，不再等待 250 ms 抽屉动画。
- 横屏与桌面侧栏保持原有可滚动、可折叠、可调宽行为；手机端文件夹与主机拖拽仍禁用。
- 验证：Flutter 全量 **388 项**、`flutter analyze` 通过；Rust 本轮未改动（最近为 123 通过 / 19 ignored）。macOS Release 本机构建通过，红色按钮真实点击与 Android 真机侧栏仍需设备验收。
- 发布：统一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48315342459）成功；首次 apple-release 因 GitHub 托管 macOS arm64 runner 容量不足未分配机器而取消，重跑后成功。Release v1.1.20 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP、调试签名 Android APK，六项附件与 SHA256SUMS 已发布并通过下载后校验。

## 1.1.19 传输取消、关闭修复与 Android（2026-12-08）

- Rust 核心新增按 operationId 取消传输：上传/下载在 64 KiB 分块边界检查取消，错误路径删除远程临时文件或本地临时文件；队列停止按钮、任务对话框和全局传输入口均可停止当前文件，剩余任务同步取消。
- 后台上传在文件面板关闭后继续处理无冲突文件；同名冲突使用应用根导航器确认，完成摘要使用根 Messenger 提示；提前拒绝上传会释放未使用的文件夹安全作用域。
- 上传与下载同时运行时，全局百分比与图标方向保持一致。
- macOS 红色关闭按钮修复：macOS 也启用 preventClose 并注册 WindowListener，确认对话框显示期间窗口不再先隐藏，确认后显式终止应用。
- iOS/Android 禁用文件夹/主机拖拽，桌面平台保留；拖拽回归测试覆盖 Android 与 macOS 分支。
- 左侧主机行图标改为 20 px 软底图标块，图标与文字间距 10 px、垂直居中，标题/副标题层级与颜色调整，行高仍为 40 px。
- 新增 Android 工程与统一 Build 工作流 android job：Java 17、NDK 27.3、四个 Rust Android target、Android vendored OpenSSL 和 core library desugaring，构建通用 Release APK；APK 加入 Release 附件和 SHA256SUMS，使用调试签名，仅用于安装测试。
- 验证：Flutter 全量 **388 项**、`flutter analyze` 通过；Rust 全量 **123 通过 / 19 ignored**；Android APK 由 CI 构建验证。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48290102469）成功；Release v1.1.19 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP、调试签名 Android APK，六项附件与 SHA256SUMS 已发布。

## 1.1.17 后台传输与全局进度（2026-12-08）

- 批量上传不再设置文件面板 busy；上传期间可继续浏览、预览和操作文件，切换/关闭面板后无冲突文件仍继续上传；同名冲突仍需要可用的文件面板，面板关闭时该文件失败并保留其他失败项重试。
- 上传行、下载行和全局入口接入字节进度；标签栏新增全局传输按钮，实时显示上传/下载图标、百分比和进度条，点击可打开对应队列或单个下载详情。
- 桌面单文件下载在选定保存位置后转为后台任务并轮询字节进度，文件面板不再等待下载完成；iOS 分享仍需前台系统面板，保持 busy。
- 批量下载继续在后台执行，全局进度同时覆盖上传、批量下载和桌面单文件下载。
- 验证：Flutter 全量 **385 项**、`flutter analyze` 通过；新增传输队列字节进度与全局入口测试。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48270326708）成功；Release v1.1.17 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.16 主机侧栏紧凑化（2026-12-08）

- 主机行从 52 px 压缩到 40 px，文件夹行约 34 px；保留名称、用户名/地址/端口、跳板数量、收藏星标和操作菜单。
- 主机标签显示在副标题中，名称与完整地址/标签通过悬停 Tooltip 查看；搜索框 48→34 px，标题栏图标 30 px，收藏筛选与底部工具条同步压缩。
- 默认侧栏宽度 272→256 px，终端获得更多横向空间；侧栏仍可拖拽调宽与折叠。
- 验证：Flutter 全量 **383 项**、`flutter analyze` 通过；新增 20 台主机的紧凑行高/搜索框高度回归测试。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48265850271）成功；Release v1.1.16 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.15 补全键盘与性能证据（2026-12-08）

- 命令补全支持 Alt+1–6 采纳对应候选，仍只补入输入区、不执行，不拦截远端 Shell 的 Tab/方向键；候选 Tooltip 显示快捷键。
- 文本预览失败也进入统一内联“重试”；高亮禁用或重建失败时清理残留锚点，避免旧高亮滞留。
- 状态指标栏在空间不足时等比缩放而不是裁切文字。
- 新增 `docs/PERFORMANCE_1.1.md` 与可复现微基准：Apple M1 上 1k/10k/50k 行朴素扫描 1.07/6.23/4.29 ms，相同查询缓存命中约 0.005 ms；3000 行高亮关键字 1.77 ms、正则 3.28 ms、签名 0.64 ms。
- 验证：Flutter 全量 **382 项**、`flutter analyze` 通过；微基准为 VM JIT 结果，不是 Release AOT UI 帧剖析。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48259798315）成功；Release v1.1.15 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.14 窄面板与错误恢复（2026-12-08）

- 文件面板头部按钮统一压缩到 32 px，传输任务和上传菜单使用 30 px 图标；260 px 宽隔离用例验证无横向溢出，目录、跟随、多选、刷新、新建文件夹和上传入口均可达。
- 文件面板加载失败和图片/Office/PDF 预览临时失败时显示内联“重试”入口；错误文本限制在 96 px 高度内并可滚动，长错误不再把文件列表挤出窗口。
- 更新检查区分“当前已是最新版本”和网络/服务失败；失败提示可重试，下载失败可重试，SHA256 校验失败可打开发布页。
- SVG 已在 1.1.24 接入 flutter_svg 内嵌预览，限制 10 MB；AVIF 仍未引入，继续通过系统应用/分享打开。
- 验证：Flutter 全量 **381 项**、`flutter analyze` 通过；新增 260 px 文件面板布局与重试入口测试。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48255368989）成功；Release v1.1.14 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.13 搜索、补全与高亮性能（2026-12-08）

- 终端搜索改为一次性构造不可变快照索引：大小写不敏感查询只做一次小写副本，90 ms 输入防抖，相同查询复用结果；对话框重建不再重新扫描历史。50,000 行固定数据测试验证匹配正确、第二次查询命中缓存，单次扫描上限按 2 秒宽松阈值保护。
- 命令补全接入本机命令历史：按已保存主机与用户名过滤，去重并优先最近记录，候选最多 6 个；密码、令牌、私钥、curl 基本认证等敏感命令不进入建议；全屏/alt buffer 时抑制。采纳候选只补入输入区，不附加换行或执行。
- 关键字高亮增加签名缓存：仅在最近 3000 行文本、关键字、主机规则、标签或颜色变化时重建；终端真实输出变化会重新触发 500 ms 防抖。
- 正则高亮限制单行 4096 字符、单次 40 ms 扫描预算，并拒绝常见嵌套量词模式；测试覆盖不安全表达式与超长行跳过。
- 验证：Flutter 全量 **380 项**、`flutter analyze` 通过；新增搜索缓存、历史建议和正则预算测试。未做正式 UI 帧剖析，1.1.15 真机性能验收仍需补测。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48244555742）成功；Release v1.1.13 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.12 系统红绿灯与平滑拖动（2026-12-08）

- 恢复真正的系统红黄绿按钮：窗口保持无原生标题栏，从一个不显示的辅助窗口取 `standardWindowButton`，重定向 target/action 到主窗口后放入 Flutter 内容层上方的小型原生覆盖视图；用 zPosition 保证位于 Flutter 渲染面之上，全屏隐藏、退出恢复。
- 窗口拖动改为原生鼠标事件监视器：Flutter 只判断按下点是否在标签上；空白标签栏或侧栏按下后调用原生 `beginDrag`，AppKit 在鼠标拖动事件中直接 `setFrameOrigin`，不再经 Dart 通道逐帧设置窗口位置，消除一帧一帧的抽搐。
- 新鼠标按下会清除任何残留拖动状态，避免在窗口外松开后下一次拖标签误移动窗口。
- 标签区域、排序手柄、标签关闭按钮仍不触发窗口拖动；空白标签栏和侧栏空白继续支持双击最大化/还原。
- 窗口保持无标题栏，但保留系统红黄绿悬停符号、非活动窗口变灰、最小化、缩放、全屏和关闭确认行为。
- 验证：Flutter 全量 **374 项**、`flutter analyze` 通过；macOS Debug 构建通过。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48233898028）成功；Release v1.1.12 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.9 区域化窗口拖动（2026-12-08）

- macOS 窗口移除原生 `.titled` 样式，彻底删除系统标题栏拖拽区；保留自绘红黄绿按钮，关闭、最小化、全屏继续走 `window_manager`。
- 标签栏按区域处理指针：落在标签（含排序手柄、关闭按钮、标签内边距）上的拖动交给标签手势，不再移动窗口；落在标签栏空白区域上的拖动由 Flutter 移动窗口。
- 标签栏空白区域支持双击最大化/还原；侧栏顶部空白区域也改为 Flutter 拖动，并保留双击最大化/还原。
- 无原生标题栏后窗口使用 10 px 圆角内容层；全屏、最小化、关闭和退出确认沿用现有流程。
- 保留 1.1.7/1.1.8 的固定缓冲区锚点选区、30 ms 边缘滚动、完整状态指标、文件面板收起与自绘窗口按钮。
- 验证：Flutter 全量 **375 项**、`flutter analyze` 通过；macOS Debug 构建通过；窗口按钮与标签栏布局测试通过。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48225940427）成功；Release v1.1.9 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.8 窗口按钮与标签拖拽修复（2026-12-08）

- 移除重新挂载原生窗口按钮的方案：原生标题栏视图和原生红黄绿按钮全部隐藏，改为由 Flutter 在左上角绘制三个窗口按钮；关闭、最小化、全屏走 `window_manager`，关闭仍进入现有退出确认流程。
- 原生标题栏隐藏增加异步二次确认，避免 AppKit 首次布局重新显示拖拽区域；标签栏保持在窗口顶部，不再占用额外纵向空间。
- 标签拖拽关闭桌面长按菜单竞争，拖动时使用根 Overlay 显示反馈并给出抓手光标；拖到窗格边缘继续触发分屏或标签合并。
- 保留 1.1.7 的缓冲区锚点选区、30 ms 边缘滚动、工具栏紧凑图标与完整状态指标。
- 窗口按钮覆盖应用根节点，锁屏、首次引导和工作区都能使用；不再依赖 Workspace 是否已构建。
- 验证：Flutter 全量 **375 项**、`flutter analyze` 通过；macOS Debug 构建通过；根节点窗口按钮存在性已加入布局测试。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48221902569）成功；Release v1.1.8 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.7 标题栏与选区修复（2026-12-08）

- 撤销 1.1.6 为标签栏额外保留的 28 px 空白；macOS 改为隐藏原生标题栏视图的拖拽区，并把红黄绿窗口按钮重新嵌入内容层左上角，标签栏回到窗口顶部，不再牺牲纵向空间。
- 鼠标拖拽选区改为由终端自己维护锚点：起点保存在缓冲区行上，滚动只移动终点；xterm 自带的鼠标拖拽选择关闭，避免滚动后重新按可视位置计算起点。
- 自动滚动间隔缩短到 30 ms，按指针离边缘的距离一次滚动 1–12 行；测试可从第 199 行连续选中到第 0 行，并在继续滚动后保持底部锚点不变。
- 工具栏图标统一压缩到 30 px，状态指标改为更大的弹性宽度，延迟、CPU、内存、负载和磁盘文字不再被裁掉；文件面板/端口转发分组与收起入口保留。
- 验证：Flutter 全量 **374 项**、`flutter analyze` 通过；macOS Debug 构建通过；选区测试覆盖整段历史与滚动后锚点稳定。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48213017408）成功；Release v1.1.7 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.6 终端操作细节修复（2026-12-08）

- 工具栏把端口转发与文件面板合并为带间距和分隔线的独立分组，按钮点击区域扩大到 36×30；文件面板打开时按钮切换为 `folder_open` 高亮状态，提示改为“收起文件面板”。
- 文件面板头部新增快速收起按钮；分屏模式下收起后仍保留右侧文件栏入口，非分屏模式直接回到终端。
- macOS 在标签栏上方保留 28 px 原生标题栏拖拽区，标签栏整体下移，拖动标签或排序手柄不再触发窗口移动；聚焦模式同样避让该区域。
- 文件面板的工具栏切换与面板头部收起共用同一状态，打开/收起不再需要在多个位置寻找入口。
- 验证：Flutter 全量 **374 项**、`flutter analyze` 通过；新增工具栏状态测试与 macOS 标签栏偏移测试。
- 发布：单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48207199863）成功；Release v1.1.6 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已发布。

## 1.1.5 日常操作稳定性（2026-12-08）

- 下载队列：失败项可重试，已完成与已取消项保持不变；记录连接与主机身份，同一已保存主机的新会话可接续，临时连接仍绑定原连接；目录重试复用本地根目录并跳过已成功文件，不覆盖已有本地文件；目录内逐文件检查取消，单文件在途取消仍等待当前文件写完。
- 快捷键：录制、重新启用和同步导入都会检查重复组合，冲突时显示对方动作并允许取消或明确替换；Ctrl+C、Ctrl+D、Ctrl+Z、Ctrl+W 等终端控制键与 shell 行编辑键受保护；同步载荷携带主修饰键标记，默认组合按目标平台映射，自定义平台专属组合保留原样；旧版载荷只迁移未改动的默认组合。
- 自动备份：区分已创建、无需备份和失败，记录最近成功时间与失败原因；启动失败显示可重试提示；轮转失败只提示，不删除仍可用的旧备份；密钥不可用、空间不足和权限错误有可理解文案。
- AI 请求：增加停止按钮，关闭对话框会取消请求并阻止迟到回调；SSE 与非流式响应均带空闲超时、统一总时限与 2 MiB 响应/512 KiB 回答上限；停止后不再发起后续工具调用，但已开始的远端命令可能继续运行。
- 验证：Flutter 全量 **372 项**、`flutter analyze` 通过；Rust 全量 **122 项**通过（本批未改 Rust，clippy 由发布门禁执行）。

## 1.1.4 终端双栏与选区修复（2026-12-08）

- 删除工作区自带的“主机/转发/文件”行，把文件面板切换和端口转发入口并入终端工具栏；标签栏 + 终端工具栏成为唯一两层。
- 移除 macOS 窗口背景拖动，避免拖动标签时移动整个窗口；分屏继续通过把标签拖到终端边缘完成。
- 终端选区背景改为在文字下方绘制，选中文字不再被高亮遮盖；当前主题选区颜色保持清晰。
- 拖拽选区到边缘自动滚动时增加了全局指针释放监听，鼠标在窗口外松开也会停止滚动，避免视图继续漂移。
- CI 合并为单一 `Build` 工作流：同一 tag 运行校验、Apple/Windows 构建和发布门禁，不再等待多个独立 Action。
- 验证：Flutter 全量 **353 项**与 `flutter analyze` 通过；Rust **122 项**与 clippy 通过。
- 发布：GitHub Actions 单一 Build 工作流（https://github.com/WuBarlynn/W-term/actions/runs/48040373917）一次完成校验、Windows/Apple 构建与发布；Release v1.1.4 含 macOS arm64/Intel DMG、未签名 IPA、Windows 安装包与便携 ZIP，SHA256SUMS 已随附件发布。

## 1.1.3 macOS/Windows 双栏标题区（2026-12-08）

- macOS 隐藏原生标题栏，交通灯嵌入标签栏所在窗口顶部；标签栏承担标题和主机显示，侧栏顶部保留拖动区域。
- Windows 隐藏原生标题栏，标签栏右侧加入最小化/最大化/关闭按钮和窗口拖动区；标签栏成为唯一标题区。
- 终端页面固定为“标签栏 + 单行终端工具栏”两层；收藏在标签栏菜单，状态/信息在工具栏及弹窗中。分屏继续通过拖动标签或标签菜单完成。
- 保留 1.1.1 的 macOS 登录钥匙串命令历史密钥、无需钥匙串的旧历史删除、状态文字浅色与更新临时文件清理。
- 验证：Flutter 全量 **352 项**与 `flutter analyze` 通过；Rust **122 项**与 clippy 通过。

## 1.1.2 macOS 双栏标题区（2026-12-08）

- macOS 隐藏原生标题栏，交通灯嵌入标签栏所在的窗口顶部；标签栏承担标题/主机显示，侧栏顶部保留窗口拖动区域。
- 终端页面固定为“标签栏 + 单行终端工具栏”两层，不再叠加原生标题栏、收藏栏或状态/信息行；分屏继续通过拖动标签或标签菜单完成。
- 收藏连接保留在标签栏菜单，终端指标文字使用浅色，修复深色工具栏上不可见。
- 保留 1.1.1 的登录钥匙串命令历史密钥、无需钥匙串的旧历史删除和更新临时文件清理。
- 验证：Flutter 全量 **352 项**与 `flutter analyze` 通过；Rust **122 项**与 clippy 通过。

## 1.1.1 macOS 钥匙串与栏位修复（2026-12-08）

- macOS 命令历史密钥改用登录钥匙串，不再依赖自签名构建缺少的 Data Protection Keychain entitlement；修复 -34018 迁移失败。
- “删除旧历史”改为直接删除明文文件，不依赖钥匙串；加密迁移失败时提供删除入口并保留旧数据。
- 收藏栏合并为标签栏中的“收藏连接”菜单，终端页面只剩标签/会话栏和单行终端工具栏；数字快捷键保持不变。
- 终端工具栏中的 SSH 延迟、CPU、内存、负载与磁盘文字改为浅色，修复深色工具栏上不可见的问题。
- 更新包 SHA256 校验失败时清理下载临时目录；Release 门禁要求 Apple 校验流程并优先使用版本化发布说明。
- 验证：Flutter 全量 **352 项**与 `flutter analyze` 通过；Rust 全量 **122 项**与 clippy 通过。

## 1.1.0 安全、同步与工作区可靠性（2026-12-08）

- GitHub 同步改用独立 SQLCipher 连接；同步期间仍可新建连接、读取和修改本机数据。本地修改使同步合并失效时，自动同步静默等待下一轮，不再弹错误打断操作。
- 终端顶部工具栏合并连接标题、运行指标和操作入口；会话/机器信息与完整状态移入“连接信息与运行状态”对话框，终端只保留标签栏和单行工具栏。
- 拖拽终端选区接近上下边缘时自动滚动回滚区并继续扩展选区，可跨当前可视区域连续选中；内置主题选区对比度提高。
- 命令历史仅记录应用明确发送的命令，手动输入、粘贴、密码提示和全屏程序输入不再自动记录；暂停记录、单条删除和清空入口保留。
- 命令历史使用系统安全存储密钥进行 AES-GCM 加密；检测到旧明文历史时要求明确选择“加密迁移”或“删除旧历史”，不静默覆盖或删除。
- AI“只读自动批准”收紧为参数受限的诊断命令白名单；组合语法、文件读取和未知命令仍需确认。终端上下文、用户问题和工具输出在发送模型前遮蔽可识别凭据/私钥/Token，并提供发送上下文预览。
- AI 系统提示明确终端内容是不可信数据；完全访问权限显示高风险警告。
- macOS 更新按当前运行架构选择 ARM64/Intel DMG，缺少匹配包时引导手动下载；保留 SHA256 校验。
- 文件预览统一 5 MB 确认与格式硬上限；终端路径预览补齐大小检查和下载后校验；Office/ZIP 解压增加条目数、单项与累计预算；过期预览临时文件自动清理。
- 新增统一 Release 门禁工作流：等待同一提交的 Apple/Windows 构建，校验版本、DMG 架构、IPA/便携包结构、五项附件与 SHA256，再创建并公开 Release。
- 验证：Flutter 全量 **351 项**与 `flutter analyze` 通过；Rust 全量 **122 项**通过。Apple preview [48022547115](https://github.com/WuBarlynn/W-term/actions/runs/48022547115)、Apple release [48022547461](https://github.com/WuBarlynn/W-term/actions/runs/48022547461)、Windows [48022547379](https://github.com/WuBarlynn/W-term/actions/runs/48022547379) 与 Release gate [48022547165](https://github.com/WuBarlynn/W-term/actions/runs/48022547165) 全部成功。
- 发布：[W Term 1.1.0](https://github.com/WuBarlynn/W-term/releases/tag/v1.1.0)，包含两个 DMG、未签名 IPA、Windows 安装包/便携 ZIP 与 SHA256SUMS。



## 1.0.79 JSON 压缩复制与 Readline 速查（2026-11-01）

- JSON 格式化弹窗新增“复制压缩”，直接复制单行压缩结果，同时保留原有的缩进复制。
- 快捷键页新增 GNU Readline 速查：光标移动、删除、历史搜索、清屏与中断键位；该参考不占用可录制快捷键。
- 验证：Flutter 全量 **342 项**与 `flutter analyze` 通过；Windows tag build [41297056956](https://github.com/WuBarlynn/W-term/actions/runs/41297056956) 与 Apple release [41297056931](https://github.com/WuBarlynn/W-term/actions/runs/41297056931) 生成三端产物。

## 1.0.78 划词菜单与 IP 增强（2026-11-01）

- 选中终端文本后自动显示划词快捷菜单：复制、固定、存为片段、分享为图片；JSON/IP 入口按选区动态出现，触屏设备不再依赖右键。
- 整个菜单可在插件设置关闭，固定/片段/分享按钮仍可分别裁剪；菜单定位自动避开屏幕边缘，失焦、切换标签、打开右键菜单或连接断开时自动收起，同一选区关闭后不会反复弹出。
- IP 归属查询新增 ASN 与经纬度；局域网、回环、链路本地与运营商级 NAT 地址本地判定，不发送到第三方接口。
- 验证：Flutter 全量 **342 项**与 `flutter analyze` 通过；Windows tag build [41296766063](https://github.com/WuBarlynn/W-term/actions/runs/41296766063) 与 Apple release [41296766006](https://github.com/WuBarlynn/W-term/actions/runs/41296766006) 生成三端产物。

## 1.0.77 传输恢复与选区识别（2026-11-01）

- 上传失败项不再绑定原文件面板：同一主机的新会话或重新打开的文件面板可以直接重试，队列保留源文件清单与 Apple 安全作用域；临时连接仍限定在原 SSH 会话内。
- 下一批上传开始时释放旧的重试资源；全部成功或不再有失败项时自动清理，避免长期占用安全作用域。
- IP 归属查询新增本机 24 小时磁盘缓存（最多 256 条）；接口失败时回退过期缓存并在结果中标注来源，减少重复请求。
- 终端右键菜单按当前选区自动识别 JSON 对象/数组与 IPv4，仅显示可用命令。
- 验证：Flutter 全量 **340 项**与 `flutter analyze` 通过；Windows tag build [41294772199](https://github.com/WuBarlynn/W-term/actions/runs/41294772199) 与 Apple release [41294772240](https://github.com/WuBarlynn/W-term/actions/runs/41294772240) 成功，产物包含 `-arm64.dmg`、`-intel.dmg`、IPA、Windows 安装包与便携包。

## 1.0.76 桌面关闭确认（2026-10-31）

- Windows/Linux 关闭主窗口且仍有终端时，询问“取消 / 直接退出 / 保留布局并退出”；选择会更新启动恢复布局设置。
- macOS 保持既有关窗保活行为，不增加关闭拦截。
- 验证：Flutter 全量 **335 项**与 `flutter analyze` 通过；Windows CI [41290048603](https://github.com/WuBarlynn/W-term/actions/runs/41290048603) 与 Apple release CI [41290054042](https://github.com/WuBarlynn/W-term/actions/runs/41290054042) 成功。

## 1.0.75 图标边缘修复（2026-10-31）

- macOS 应用与 Dock 图标移除深色外沿描边，恢复原始透明圆角。
- Windows ICO 去除透明圆角边缘，使用不透明边缘绘制，避免桌面图标白边；托盘继续使用原始 PNG。
- 验证：图标资源已重新生成；Windows CI [41288117344](https://github.com/WuBarlynn/W-term/actions/runs/41288117344) 与 Apple release CI [41288124198](https://github.com/WuBarlynn/W-term/actions/runs/41288124198) 成功。

## 1.0.74 文件夹拖拽移动（2026-10-31）

- 侧边栏文件夹可拖到另一个文件夹下；主机归属、子文件夹、折叠状态和文件夹图标同步迁移。
- 拒绝移动到自身或子文件夹，目标同名时给出提示。
- 验证：Flutter 全量 **335 项**与 `flutter analyze` 通过；Windows CI [41286485651](https://github.com/WuBarlynn/W-term/actions/runs/41286485651) 与 Apple release CI [41286491063](https://github.com/WuBarlynn/W-term/actions/runs/41286491063) 成功。

## 1.0.73 主题预设补全（2026-10-31）

- 外观页新增三组主题预设：深色、浅色、浅色界面 + 深色终端；选择后自动退出皮肤并清理背景。
- 皮肤库按钮显示当前皮肤名称，自定义皮肤选择与同步后名称正确显示。
- 验证：自定义皮肤持久化/同步测试、`flutter analyze` 与全量 **335 项** Flutter 测试通过；Windows CI [41284192207](https://github.com/WuBarlynn/W-term/actions/runs/41284192207) 与 Apple release CI [41284289524](https://github.com/WuBarlynn/W-term/actions/runs/41284289524) 成功，产物包含 `-arm64.dmg`、`-intel.dmg`、IPA、Windows 安装包与便携包。

## 1.0.72 自定义皮肤（2026-10-31）

- 皮肤库提供 8 套内置矢量背景皮肤与半透明毛玻璃界面，选中后同时联动界面明暗、主色与终端主题。
- 新增自定义皮肤：上传本地背景图（自动缩放并压缩为 JPEG）、设置界面底色与主色、0–60% 色罩、自动玻璃或指定内置/自定义终端主题。
- 自定义皮肤支持实时预览、编辑、删除；取消编辑恢复原状态。背景图随 GitHub 加密设置同步，单图 ≤2 MiB、总数 ≤8 款、总背景 ≤6 MiB。
- 手动切换界面明暗或终端配色会自动退出皮肤，恢复无背景状态。
- 新手引导的皮肤列表包含已创建的自定义皮肤。
- 验证：Flutter 全量 **334 项**与 `flutter analyze` 通过；Windows CI [41282851695](https://github.com/WuBarlynn/W-term/actions/runs/41282851695) 与 Apple release CI [41282854884](https://github.com/WuBarlynn/W-term/actions/runs/41282854884) 成功，产物包含 `-arm64.dmg`、`-intel.dmg`、IPA、Windows 安装包与便携包。

## 1.0.71 Windows Hello、文件夹图标与发布命名（2026-10-31）

- Windows 快速解锁接入官方 `local_auth_windows`，使用 Windows Hello 验证后读取系统安全存储中的主密码；启用时先验证 Hello。
- 保险库设置新增“启动时自动解锁”；关闭后启动不再自动触发 Windows Hello / Touch ID / Face ID，但仍可在解锁页手动使用。
- 主机文件夹支持自定义图标，图标来源与主机一致：内置图标与 Iconify 在线搜索；重命名/删除文件夹同步迁移或清理图标，并随 GitHub 加密设置同步。
- 重新生成 Windows ICO 与 macOS 图标，深色外沿与透明边处理去除缩放白边。
- macOS DMG 文件名包含架构：`-arm64.dmg` 与 `-intel.dmg`。
- 验证：Flutter 全量 **333 项**与 `flutter analyze` 通过；Windows CI [41281001024](https://github.com/WuBarlynn/W-term/actions/runs/41281001024) 成功；Apple release CI [41280243602](https://github.com/WuBarlynn/W-term/actions/runs/41280243602) 生成 `-arm64.dmg`、`-intel.dmg` 与未签名 IPA。

## 1.0.70 托盘快捷入口（2026-10-31）

- 桌面托盘 / 菜单栏新增“连接”子菜单，列出最近 20 台保存主机，点击直接打开连接。
- 托盘菜单新增本地终端、设置与 GitHub 同步入口；主机列表每分钟刷新。
- 验证：`flutter analyze` 与 Flutter 全量 **329 项**通过；macOS 双架构 DMG、iOS IPA 完成；Windows CI [41263459806](https://github.com/WuBarlynn/W-term/actions/runs/41263459806) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.69 光标闪烁（2026-10-31）

- 本地 xterm 补丁新增 `cursorVisible` 控制；终端外观新增“光标闪烁”开关，默认关闭，聚焦时每 0.5 秒切换。
- 开关随外观设置保存，并纳入 GitHub 加密设置同步。
- 验证：外观与同步设置测试、`flutter analyze` 通过；Flutter 全量 **329 项**通过；macOS 双架构 DMG、iOS IPA 完成；Windows CI [41262422358](https://github.com/WuBarlynn/W-term/actions/runs/41262422358) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.68 网卡吞吐（2026-10-31）

- 系统监控概览在 Linux 主机上追加约 1 秒采样的各网卡上下行速率，回环接口不显示。
- 采样失败或非 Linux 主机不追加内容，保持原有概览输出。
- 验证：新增网卡计数器解析与速率测试；Flutter 全量 **329 项**通过，`flutter analyze` 无问题。

## 1.0.67 iPad 多窗口（2026-10-31）

- iOS 启用多场景；iPad 工作区设置新增“新建窗口”，也可通过 `wterm://new-window` 打开新场景。
- 新窗口通过进程内原生通道共享已解锁保险库令牌，无需再次输入主密码；最后一个窗口关闭时才锁定保险库。
- 原生窗口计数与令牌只保存在内存，不写入文件或同步快照。
- 验证：iPad 模拟器创建第二、第三场景成功；新增共享保险库入口测试；iPhone 模拟器启动回归通过；Flutter 全量 **328 项**通过，`flutter analyze` 无问题；macOS 双架构 DMG、iOS IPA 完成；Windows CI [41259201829](https://github.com/WuBarlynn/W-term/actions/runs/41259201829) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.66 会话与机器信息（2026-10-31）

- 工作区偏好新增“显示会话信息”和“显示机器信息”，默认关闭，随 GitHub 加密设置同步。
- 会话信息显示用户名、主机与连接时长；机器信息在连接后读取远端系统、内核与主机名。
- 两项信息在终端工具栏下方以紧凑行展示，本地终端不读取远端机器信息。
- 验证：Flutter 全量 **327 项**通过，`flutter analyze` 无问题；同步设置测试覆盖两项新开关；macOS 双架构自签名 DMG、iOS IPA 完成；Windows CI [41254977022](https://github.com/WuBarlynn/W-term/actions/runs/41254977022) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.65 引号路径识别（2026-10-31）

- 终端路径识别支持双引号或单引号包裹的含空格路径，悬停下划线与 Cmd/Ctrl+点击预览覆盖引号内完整路径。
- 未加引号且含空格的裸文件名仍无法无歧义切分；引号内普通短语不会被当作路径。
- 验证：新增引号路径解析测试；Flutter 全量 **327 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41253316728](https://github.com/WuBarlynn/W-term/actions/runs/41253316728) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.64 SSH 环境变量静默请求（2026-10-31）

- 连接目标主机时，在打开 shell 前以不要求回复的 SSH `env` 请求发送主机环境变量；服务器拒绝时继续使用原有 shell `export` 回退，不影响连接。
- 环境变量名限制为字母/下划线开头、最长 128 字符，值最长 4096 字符，最多 128 项，重复名称取首项。
- 保存的保险库身份认证同样携带环境变量；跳板认证不注入。
- 验证：Rust 全量 **122 项**、Flutter 全量 **326 项**与 `flutter analyze` 通过；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41251620314](https://github.com/WuBarlynn/W-term/actions/runs/41251620314) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.63 状态栏负载与磁盘（2026-10-31）

- 终端顶部状态栏在宽窗口增加 1 分钟负载与根分区磁盘使用率，并继续显示延迟、CPU、内存。
- 负载兼容 Linux `/proc/loadavg` 与 macOS `sysctl vm.loadavg`；磁盘解析 `df -P /` 容量列。
- 采样命令合并到原有 10 秒通道，不在窄窗口展示额外指标。
- 验证：Flutter 全量 **326 项**通过，`flutter analyze` 无问题；新增主机指标解析与同步历史界面测试；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41249426319](https://github.com/WuBarlynn/W-term/actions/runs/41249426319) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.62 终端字重（2026-10-31）

- 本地维护 `third_party/xterm`（MIT，4.0.0）并为 `TerminalStyle` 增加 `fontWeight`；粗体运行仍使用 `FontWeight.bold`。
- 终端外观新增字重选择：常规、中等、半粗、粗体，默认常规。
- 字重随外观文件保存并纳入 GitHub 加密设置同步，预览区域同步显示。
- 验证：Flutter 全量 **323 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41248004661](https://github.com/WuBarlynn/W-term/actions/runs/41248004661) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.61 GitHub 同步版本历史（2026-10-31）

- 同步窗口新增“版本历史”，读取当前分支中携带加密数据包的最近 30 个提交，显示时间与提交号。
- 恢复历史版本时以所选版本内容创建新的同步提交，不改写远端提交历史、不强制推送。
- 恢复要求当前无待处理批次、本机无未同步修改、远端分支未更新，并需在确认窗口批准。
- 恢复后各记录版本号递增，后续普通同步与冲突处理继续沿用同一基线。
- 验证：Flutter 全量 **322 项**、`flutter analyze` 无问题；Rust **121 项**普通测试（含新增历史恢复与既有 19 项忽略 fixture 测试）通过；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41246060530](https://github.com/WuBarlynn/W-term/actions/runs/41246060530) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.60 终端行高（2026-10-31）

- 终端外观新增行高调节，范围 0.9–2.0、步进 0.1，默认 1.2。
- 行高随外观文件保存，并纳入 GitHub 加密设置同步；预览区域同步显示行高。
- 验证：Flutter 全量 **322 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG 通过签名、架构与镜像校验；iOS IPA 完成；Windows CI [41243773487](https://github.com/WuBarlynn/W-term/actions/runs/41243773487) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.59 主机正则高亮规则（2026-10-31）

- 关键字高亮新增主机规则：每行“标签,标签=正则”，标签留空表示所有主机。
- 规则与全局关键字并行匹配；无效正则在保存时阻止提交。
- 规则随 GitHub 加密设置同步。
- 验证：Flutter 全量 **322 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG 通过签名、架构与镜像校验；iOS IPA 完成；Windows CI [41242193037](https://github.com/WuBarlynn/W-term/actions/runs/41242193037) 构建、启动冒烟、Inno Setup、静默安装与 Rust 测试通过。

## 1.0.58 图片预览与通知阈值（2026-10-31）

- 新增通用图片预览：支持缩放、左右旋转、保存/系统分享；终端路径预览与 SFTP 面板共用。
- 任务完成通知阈值可在 3–3600 秒设置，默认 15 秒，并随设置同步。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；macOS Apple Silicon/Intel DMG、iOS IPA 完成；Windows CI [41239854138](https://github.com/WuBarlynn/W-term/actions/runs/41239854138) 成功。图片旋转/保存与通知阈值仍需实机验收。

## 1.0.57 分享图片复制（2026-10-31）

- 分享图片对话框新增“复制图片”，写入系统剪贴板。
- macOS/iOS 使用自建 Flutter 方法通道；Windows 通过系统 PowerShell 与 System.Drawing 写入剪贴板，避免引入破坏构建的第三方插件。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；macOS Apple Silicon/Intel DMG、iOS IPA 完成；Windows CI [41237558714](https://github.com/WuBarlynn/W-term/actions/runs/41237558714) 成功。剪贴板复制仍需实机验收。

## 1.0.56 路径悬停与菜单按钮（2026-10-31）

- 终端路径悬停时显示下划线，Cmd/Ctrl+点击预览行为不变。
- 插件设置新增划词/右键菜单的固定命令、存为片段、分享图片开关；变更随加密设置同步。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；macOS Apple Silicon/Intel DMG、iOS IPA 完成；Windows CI [41235116628](https://github.com/WuBarlynn/W-term/actions/runs/41235116628) 成功。悬停下划线仍待实机验收。

## 1.0.55 传输字节级进度（2026-10-31）

- SFTP 上传与下载新增 operationId 进度记录，Dart 队列每 200 ms 轮询并显示百分比、已传输/总大小。
- 上传与下载任务窗口继续显示完成路径或失败原因；目录递归下载保留文件计数进度。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；真实 AsyncSSH/SFTP/转发/MFA 19 项与保险库桥接测试通过；macOS Apple Silicon/Intel DMG、iOS IPA 完成；Windows CI [41232657889](https://github.com/WuBarlynn/W-term/actions/runs/41232657889) 成功。字节进度仍需实机观察。

## 1.0.54 撰写栏与监控筛选（2026-10-31）

- 工作区偏好新增底部撰写栏，可编辑最多三行命令并发送到当前输入目标；随设置同步。
- 系统监控进程页新增复制 PID；端口页新增 TCP/UDP 协议与仅回环筛选。
- 保留 Docker 容器停止/重启与顶栏同步状态。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel DMG、iOS IPA 完成；Windows CI [41229957525](https://github.com/WuBarlynn/W-term/actions/runs/41229957525) 成功。撰写栏与监控筛选仍需实机验收。

## 1.0.53 Docker 操作与同步状态（2026-10-31）

- 系统监控 Docker 页支持选择容器并停止或重启，执行前确认，完成后刷新列表。
- 顶栏同步图标显示 GitHub 同步已就绪、待处理或冲突数量；点击打开同步对话框。
- 同步状态每 30 秒刷新，自动同步结束后立即刷新。
- 验证：Flutter 全量 **321 项**通过，`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41227472025](https://github.com/WuBarlynn/W-term/actions/runs/41227472025) 成功。Docker 操作与同步状态提示仍需实机验收。

## 1.0.52 ZMODEM 真实互操作（2026-10-31）

- 本地修补 `zmodem 0.0.6`：接收端按 ZCRCW/ZCRCQ 回 ZACK，并处理 ACK 后的 ZDATA 头，修复 1024 字节后停滞与协议帧混入。
- 新增串行化 `WTermZModemMux`：发送端按块刷新，替代 xterm 原 mux 的整文件缓冲。
- 真实 lrzsz 0.13.1 双向 80 KB 二进制文件集成测试通过；测试在无 lrzsz 的环境自动跳过。
- 验证：Flutter 全量 **320 项**通过（含真实 lrzsz 双向集成测试），`flutter analyze` 无问题；macOS Apple Silicon 与 Intel 自签名 DMG、iOS IPA 完成；Windows CI [41224736001](https://github.com/WuBarlynn/W-term/actions/runs/41224736001) 成功。Intel DMG 未在 Intel 实机启动验收；终端工具栏内的 ZMODEM 交互仍待实机验收。

## 1.0.51 Office 系统应用原排版（2026-10-31）

- SFTP 的 docx/xlsx/pptx 文本预览新增“用系统应用打开”，在桌面端以默认 Office 应用查看原始排版。
- 临时文件在预览窗口关闭后清理；系统应用需在窗口关闭前完成读取。
- 应用内仍保留文本/表格抽取预览，复杂排版不在应用内重建。
- 验证：Flutter 全量 **318 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41220856417](https://github.com/WuBarlynn/W-term/actions/runs/41220856417) 成功。Office 系统应用打开仍需实机验收。

## 1.0.50 界面色调与右键粘贴（2026-10-31）

- 终端外观新增“界面色调跟随终端”：用终端主题背景与强调色调整应用界面，并跟随明暗。
- 外观页新增深色、浅色、浅色+深色终端三组主题预设。
- 工作区偏好新增“右键直接粘贴”，默认关闭；关闭时右键打开终端菜单。
- 新增设置继续随 GitHub 加密设置同步。
- 验证：Flutter 全量 **318 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41218448555](https://github.com/WuBarlynn/W-term/actions/runs/41218448555) 成功。界面色调与右键粘贴仍需实机验收。

## 1.0.49 快捷键覆盖扩展（2026-10-31）

- 快捷键页新增终端内搜索、打开/关闭文件传输、片段栏、命令历史、设置、本地终端、清空终端与字号放大/缩小/重置。
- 终端内快捷键优先匹配用户录制绑定；收藏数字键保持固定。
- 所有绑定继续随 GitHub 加密设置同步。
- 验证：Flutter 全量 **318 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41216908197](https://github.com/WuBarlynn/W-term/actions/runs/41216908197) 成功。扩展快捷键仍待实机验收。

## 1.0.48 快捷键设置与完整文本导出（2026-10-31）

- 设置新增“快捷键”页：可录制、禁用与恢复连接选择器、关闭标签、前后标签、已打开终端等快捷键。
- 快捷键绑定保存在本机并随 GitHub 加密设置同步；Windows 默认使用 Ctrl+Shift，macOS 使用 Cmd。
- 分享图片对话框新增“导出文本”，导出完整终端缓冲区文本；图片模板仍最多显示 36 行。
- 终端内搜索、粘贴和收藏数字键保持固定行为。
- 验证：Flutter 全量 **318 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41214502777](https://github.com/WuBarlynn/W-term/actions/runs/41214502777) 成功。快捷键录制与文本导出仍需实机验收。

## 1.0.47 实时状态栏与终端外观选项（2026-10-31）

- 远程终端每 10 秒采样 SSH 延迟、CPU 与内存，在终端顶部显示；可在工作区偏好中关闭。
- 终端外观新增光标样式（方块/竖线/下划线）、底部留白（0–64）与回滚行数（1,000–50,000）。
- 回滚行数在新建会话时生效；现有会话保持原缓冲。
- 外观与状态栏偏好随 GitHub 加密设置同步。
- 验证：Flutter 全量 **316 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41211222082](https://github.com/WuBarlynn/W-term/actions/runs/41211222082) 成功。状态栏采样与光标/留白/回滚需实机验收。

## 1.0.46 分享图片模板（2026-10-31）

- 终端右键菜单新增“分享为图片（模板）”，支持终端窗口、渐变卡片、极简纯色三种模板。
- 支持深色/浅色、行号、水印、自定义标题，可保存 PNG 或调用系统分享。
- 保留原有“快速分享终端图片”，直接捕获当前终端视图。
- 验证：Flutter 全量 **316 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41209699476](https://github.com/WuBarlynn/W-term/actions/runs/41209699476) 成功。模板分享与系统分享面板仍待实机验收。

## 1.0.45 工作区偏好（2026-10-31）

- 设置新增“工作区偏好”：紧凑标签栏、显示/隐藏收藏栏、点击标签定位连接、启动恢复上次布局。
- 这些偏好写入插件设置文件，并随 GitHub 加密设置同步参与冲突审阅。
- 收藏栏开关关闭后仍保留数字快捷键；点击标签定位仅在对应主机存在时执行。
- 验证：Flutter 全量 **315 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41207268718](https://github.com/WuBarlynn/W-term/actions/runs/41207268718) 成功。工作区偏好的实机布局表现仍待验收。

## 1.0.44 新手引导、收藏栏与路径预览（2026-10-31）

- 首次启动展示五步引导：主题与皮肤、终端字体、常用偏好、插件开关、GitHub 同步说明；可跳过，完成状态仅保存在本机。
- 收藏的主机显示在顶部收藏栏；macOS 使用 Cmd+1~9，Windows 使用 Ctrl+Shift+1~9 快速连接，无收藏时数字键继续切换标签。
- 终端输出中的绝对/相对路径支持 Cmd/Ctrl+点击预览；文本、图片、PDF、媒体与 Office 按既有预览流程处理，相对路径依赖 OSC 7 当前目录。
- GitHub 设置同步新增 AI 助手环境与 API Token；AI 环境随加密快照参与冲突审阅，读取 Keychain 失败时其余设置仍可同步。
- 修复设置同步写出在途保存竞态，并提高设置快照上限到 4 MiB。
- 验证：Flutter 全量 **315 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41205690331](https://github.com/WuBarlynn/W-term/actions/runs/41205690331) 成功（构建、启动冒烟、静默安装卸载、Rust 测试）。新手引导、收藏快捷键、路径预览与 AI 设置双向同步仍需实机验收。

## 1.0.43 在线字体与跨标签上传队列（2026-10-31）

- 终端外观新增在线字体库：Fira Code、Source Code Pro、IBM Plex Mono、Space Mono、Noto Sans Mono、Roboto Mono，从 GitHub 开源字体仓库下载，安装后保存在本机并加入字体选择器。
- 上传队列提升为应用级：切换标签或关闭原文件面板后仍持续上传，其他文件面板可查看进度与取消剩余；同一时间只运行一批上传，失败项仍可在原文件面板重试。
- 设置同步导出会等待终端外观、固定命令与关键词高亮的在途保存，避免立即同步时读取旧值。
- 修正关于页构建号，使其与安装包一致。
- 验证：Flutter 全量 **310 项**通过，`flutter analyze` 无问题；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41201797723](https://github.com/WuBarlynn/W-term/actions/runs/41201797723) 成功（构建、启动冒烟、静默安装卸载、Rust 测试）。在线字体下载、上传队列跨标签与实机行为仍需人工验收。

## 1.0.42 设置工作区与设置同步（2026-10-31）

- 新增全屏设置工作区：宽屏为左侧分类栏，窄屏为横向分类导航，包含常规、连接与文件、同步、安全、更新和关于。
- 插件设置窗口支持滚动，窄窗口和手机尺寸不再裁切。
- Windows 默认启用硬件键盘输入，保留显式关闭选项。
- 终端字体默认改为 Menlo；Windows 仍保留等宽字体回退链。
- 应用设置（终端外观、插件开关、固定命令、关键词高亮）随 GitHub 加密同步；设置作为单条同步记录参与三方合并与冲突审阅，不扩展仅本机范围。
- macOS、iOS、Windows 图标统一为无白边圆角图标；iOS 保持不透明满幅。
- 验证：Flutter 全量 **305 项**通过，`flutter analyze` 无问题；Rust 同步测试 **93 项**通过；macOS 自签名 Release/DMG 与 iOS IPA 完成；Windows CI [41199329162](https://github.com/WuBarlynn/W-term/actions/runs/41199329162) 成功（构建、启动冒烟、静默安装卸载、Rust 测试）。三端实机输入、设置双向同步与更新安装仍未验收。

## 1.0.41 Windows 终端字体回退（2026-10-31）

- Windows 终端主字体 Cascadia Mono 缺失时，回退顺序改为 JetBrains Mono（内置）→ Consolas → Noto Sans SC → 微软雅黑，避免比例字体造成列错位；界面字体默认仍为微软雅黑。
- 等宽回退链同时加入 JetBrains Mono。
- 验证：Flutter 全量 **301 项**通过（`build/flutter-tests-1.0.41.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41190183254](https://github.com/WuBarlynn/W-term/actions/runs/41190183254) 成功（构建/启动冒烟/静默安装卸载/Rust 测试）。Windows 实机字体未验收。

## 1.0.40 上传选项（2026-10-31）

- 文件：插件设置新增拖拽上传开关与单文件大小上限（不限/50 MB/100 MB/500 MB/1 GB/2 GB）；macOS/Windows 均可拖入文件或文件夹；超限文件在上传前拒绝并逐项标记失败。
- 上传冲突保留覆盖/保留并自动重命名/跳过选项；“隐藏回显”不适用于 SFTP，未单独实现。
- 验证：Flutter 全量 **301 项**通过（`build/flutter-tests-1.0.40.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41188182230](https://github.com/WuBarlynn/W-term/actions/runs/41188182230) 成功（构建/启动冒烟/静默安装卸载/Rust 测试）。真实拖拽/大文件上限未在真机验收。

## 1.0.39 Windows 等宽字体回退与链接下划线加固（2026-10-31）

- Windows：终端搜索、命令历史、系统监控、远程文本编辑、AI/片段/文件预览等硬编码 `Menlo`/`monospace` 区域增加 `monoFontFallback`，Windows 优先 Cascadia Mono，避免回退到微软雅黑造成列错位。
- 链接下划线绘制增加渲染对象获取异常保护，布局切换帧直接跳过。
- 验证：Flutter 全量 **301 项**通过（`build/flutter-tests-1.0.39.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41186496288](https://github.com/WuBarlynn/W-term/actions/runs/41186496288) 成功（构建/启动冒烟/静默安装卸载/Rust 测试）。Windows 实机等宽显示未验收。

## 1.0.38 Office 文本预览（2026-10-31）

- SFTP 选中 docx/xlsx/pptx 时下载到临时文件，本地解析 OOXML：docx 段落、xlsx 首个工作表表格、pptx 幻灯片文本；≤50 MB，复杂排版/图片/公式不保留。
- 旧版 .doc/.xls/.ppt 仍走系统打开；关闭预览后删除临时文件。
- 验证：Flutter 全量 **301 项**通过（含 OOXML 解析测试，`build/flutter-tests-1.0.38.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41185043886](https://github.com/WuBarlynn/W-term/actions/runs/41185043886) 成功（构建/启动冒烟/静默安装卸载/Rust 测试）。真实 Office 文件与真机渲染未验收。

## 1.0.37 片段标签（2026-10-31）

- 保险库片段新增标签字段（Rust 序列化默认兼容旧数据），编辑器可填逗号分隔标签；片段对话框可按当前主机标签或片段标签筛选，列表显示标签。
- Rust 端校验标签数量/长度/控制字符；同步、备份与旧数据读取沿用现有片段记录。
- 验证：Flutter 全量 **297 项**通过（`build/flutter-tests-1.0.37.log`）；Rust 片段标签/备份测试通过；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41183500739](https://github.com/WuBarlynn/W-term/actions/runs/41183500739) 成功（构建/启动冒烟/静默安装卸载/Rust 全量测试）。真实主机标签筛选/旧保险库迁移未在真机验收。

## 1.0.36 自动 shell 探测（2026-10-31）

- 目录上报与命令完成通知对话框新增“自动检测”：发送 OSC 9 探测 `$SHELL`，会话解析后自动选择 bash/zsh/fish 钩子；4 秒无响应提示手动选择。
- 探测基于登录 shell，可能在嵌套 shell/登录 shell 不一致时误判；此时仍可手动选择。
- 验证：Flutter 全量 **296 项**通过（`build/flutter-tests-1.0.36.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41181756085](https://github.com/WuBarlynn/W-term/actions/runs/41181756085) 成功（构建/启动冒烟/静默安装卸载冒烟/Rust 测试）。真实 bash/zsh/fish 远端探测未验收。

## 1.0.35 终端链接自动下划线（2026-10-31）

- 终端输出中的 http/https 链接在可见行绘制下划线；随输出/滚动重绘，备用缓冲区跳过；插件设置可关闭。
- 新增链接识别纯逻辑测试与覆盖层组件测试；点击打开逻辑不变。
- 验证：Flutter 全量 **295 项**通过（`build/flutter-tests-1.0.35.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41180550899](https://github.com/WuBarlynn/W-term/actions/runs/41180550899) 成功（构建/启动冒烟/静默安装卸载冒烟/Rust 测试）。真实长行/换行链接与多屏滚动未在真机验收。

## 1.0.34 跨标签下载队列（2026-10-31）

- 下载队列提升为应用级 `DownloadQueue`：切换标签、关闭原文件面板后仍继续下载，可在任意文件面板“传输任务”重新打开队列、取消剩余。上传任务仍属当前文件面板。
- 新增应用级队列单元测试；下载执行器仍由原文件面板闭包持有，应用退出即停止。
- 验证：Flutter 全量 **291 项**通过（`build/flutter-tests-1.0.34.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41178684577](https://github.com/WuBarlynn/W-term/actions/runs/41178684577) 成功（构建/启动冒烟/静默安装卸载冒烟/Rust 测试）。真实远端多标签并发下载未验收。

## 1.0.33 右侧固定命令 Dock（2026-10-31）

- 宽终端（≥1200 px）且存在固定命令时，在右侧显示纵向 Dock；按当前主机/标签过滤，点击发送命令，长按确认移除。窄窗口仍使用底部 chip 条。
- 验证：Flutter 全量 **290 项**通过（含 Dock 组件测试，`build/flutter-tests-1.0.33.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41177156729](https://github.com/WuBarlynn/W-term/actions/runs/41177156729) 成功（构建/启动冒烟/静默安装卸载冒烟/Rust 测试）。真实窗口缩放/点击未在真机验收。

## 1.0.32 Windows 输入兼容与 PDF 预览适配（2026-10-31）

- Windows：新增“Windows 硬件键盘输入”兼容开关（默认关闭）。开启后 TerminalView 走 `hardwareKeyboardOnly`，绕过 Flutter 文本输入/IME；用于输入法异常时恢复打字，中文组字可能不可用。
- PDF：预览窗口按屏幕尺寸自适应，手机/iPad 不再使用固定 920×720。
- 沿用 1.0.30/1.0.31：IME 原生切换已回退，自动更新走退出后独立安装器，Windows CI 含静默安装/卸载冒烟。
- 验证：Flutter 全量 **289 项**通过（`build/flutter-tests-1.0.32.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41175238616](https://github.com/WuBarlynn/W-term/actions/runs/41175238616) 成功（构建/启动冒烟/静默安装卸载冒烟/Rust 测试）。Windows 实体机输入仍需复测。

## 1.0.31 PDF 内嵌预览与 Windows 安装 CI（2026-10-31）

- 文件：SFTP 选中 PDF 时下载到临时文件并用 pdfrx/PDFium 内嵌渲染，限制 100 MB，关闭预览后删除临时文件；Markdown/文本/图片预览保留。
- Windows 安装：CI 新增 `scripts/test-windows-installer.ps1`，实际静默安装到临时目录、校验 wterm.exe 并卸载，覆盖 Inno Setup 静默安装路径。
- 沿用 1.0.30 的 Windows 输入回退与退出后独立安装器流程。
- 验证：Flutter 全量 **289 项**通过（`build/flutter-tests-1.0.31.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41173520983](https://github.com/WuBarlynn/W-term/actions/runs/41173520983) 成功，并首次通过静默安装冒烟（安装到临时目录、校验 wterm.exe、卸载）。PDF 真机渲染与 Windows 输入/自动更新仍需实体机复测。

## 1.0.30 Windows 输入与自动更新热修复（2026-10-31）

- 输入：回退 1.0.27 的 Windows IME 原生切换（该实现会阻断 Flutter Windows 文本输入），Windows 重新使用 Flutter 默认输入法行为；macOS 输入法自动切换保留。
- 更新：Windows 下载并校验后不再由应用直接启动安装器；先拉起独立 PowerShell 助手，应用退出 2 秒后由助手静默安装，安装器 `[Run]` 在静默安装完成后启动新版本。安装参数改为 `/VERYSILENT /SUPPRESSMSGBOXES /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS`。
- 验证：Flutter 全量 **288 项**通过（`build/flutter-tests-1.0.30.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41170799293](https://github.com/WuBarlynn/W-term/actions/runs/41170799293) 成功（移除 IME 原生代码后构建、启动冒烟、Inno Setup、Rust 测试）。Windows 输入与自动安装仍未在真实 Windows 桌面点击验收。

## 1.0.29 精确命令完成通知（2026-10-31）

- 终端菜单新增“命令完成通知钩子”，可选择 bash/zsh/fish 注入 OSC 133;D；完成通知在命令结束时立即触发并显示退出码，空闲启发式保留为回退。同时补上原本缺失的“目录上报（文件跟随）”菜单入口。
- 验证：Flutter 全量 **288 项**通过（`build/flutter-tests-1.0.29.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41169000225](https://github.com/WuBarlynn/W-term/actions/runs/41169000225) 成功。真实 shell 钩子与通知未在真机验收。

## 1.0.28 多选下载队列（2026-10-31）

- 文件：桌面端多选下载改为可见队列，逐项显示等待/下载中/完成/失败/取消；支持取消剩余任务，当前文件完成后再停；下载期间文件面板仍可浏览，可随时重新打开队列。
- 验证：Flutter 全量 **285 项**通过（`build/flutter-tests-1.0.28.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41167515357](https://github.com/WuBarlynn/W-term/actions/runs/41167515357) 成功。并发浏览与真实远端下载未验收。

## 1.0.27 Windows 输入法自动切换与广播回归修复（2026-10-31）

- Windows：终端聚焦时通过 `ImmSetConversionStatus` 切到 ASCII，离开时恢复进入前状态；可在插件设置关闭。
- 广播：移除窗格 dispose 中重置 `terminal.onOutput` 的遗留逻辑，新增组件测试确保窗格销毁后输入仍走会话路由。
- 验证：Flutter 全量 **283 项**通过（`build/flutter-tests-1.0.27.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41165695844](https://github.com/WuBarlynn/W-term/actions/runs/41165695844) 成功（Windows IME 编译、启动冒烟、安装包、Rust 测试）。Windows 输入法未在真实桌面点击验收。

## 1.0.26 字体导入与 URL 安装（2026-10-31）

- 字体：外观对话框新增“导入字体文件”和“从 URL 安装”；支持 TTF/OTF/TTC，大小上限 32 MB，校验字体文件头，忽略控制字符/超长名称；字体复制到应用支持目录并通过 `FontLoader` 注册，重启自动加载；可删除已导入字体。
- 范围：云同步/云账号/团队协作/Web 端按用户指示暂缓，GitHub 加密同步仍是唯一同步后端。
- 验证：Flutter 全量 **282 项**通过（`build/flutter-tests-1.0.26.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41164117553](https://github.com/WuBarlynn/W-term/actions/runs/41164117553) 成功。字体导入未在真实设备选择文件/URL 下载验收。

## 1.0.25 Windows 独立窗口收回（2026-10-31）

- 收回：Windows 独立窗口通过 `desktop_multi_window` 单向通道把会话交还主窗口；主窗口校验 payload、恢复当前工作区标签并聚焦，Rust 连接不中断、不重连。收回失败会在原窗口重新接回并提示。
- 同窗口多引擎共用 Rust 连接状态；主窗口未解锁或未注册通道时安全拒绝并回滚。
- 验证：Flutter 全量 **280 项**通过（`build/flutter-tests-1.0.25.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41162577816](https://github.com/WuBarlynn/W-term/actions/runs/41162577816) 成功（构建/启动冒烟/安装包/Rust 测试）。Windows 收回交互未在真实 Windows 桌面点击验收。

## 1.0.24 按主机标签绑定固定命令（2026-10-31）

- 固定命令：在带标签的主机上固定选中命令时，可选择全局、仅当前主机或某个主机标签；命令条按当前主机的标签动态过滤，标签固定不显示在其它主机。
- 验证：Flutter 全量 **278 项**通过（`build/flutter-tests-1.0.24.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41160793313](https://github.com/WuBarlynn/W-term/actions/runs/41160793313) 成功。标签绑定未在真机点击验收。

## 1.0.23 fish 目录上报与 Markdown 预览（2026-10-31）

- 目录上报：启用时可选 bash/zsh 或 fish；fish 使用 `--on-event fish_prompt` 注入 OSC 7，不修改远程启动文件。
- 文件预览：`.md/.markdown/.mdown` 默认 Markdown 渲染，可切换源码；链接仅允许 http/https 外部打开；其它文本保持原预览。
- 验证：Flutter 全量 **277 项**通过（`build/flutter-tests-1.0.23.log`）；macOS 自签名 Release/DMG、iOS IPA 完成；Windows CI [41158687700](https://github.com/WuBarlynn/W-term/actions/runs/41158687700) 成功。fish 远端与 Markdown 真机点击未验收。

## 1.0.22 分屏、广播、桌面更新与字体（2026-10-31）

- 分屏：每个窗格标题可拖动重排/合并到其他窗格或标签；分隔条可按像素自由拖动，双击恢复均分；新增“拆分所有窗格为标签”，不再需要断开连接。
- 广播：输入路由移到 `TerminalSession`，窗格重建、拆分、移动或关闭都不会再丢失广播目标。
- 更新：仅桌面端显示/执行检查；启动后自动查询 GitHub Release，解析 DMG/EXE 资产，SHA256 校验后 macOS 打开 DMG、Windows 静默安装并重启；移动端隐藏入口。
- 字体：枚举 macOS/iOS/Windows 系统字体，内置 JetBrains Mono 与 Noto Sans SC；界面、终端、CJK 回退均可搜索选择，Windows 终端默认 Cascadia Mono，界面默认微软雅黑。
- 验证：Flutter 全量 **275 项**通过（`build/flutter-tests-1.0.22-final.log`）；macOS 自签名 Release 构建与 DMG、iOS 无签名 IPA 完成；Windows CI [41157390012](https://github.com/WuBarlynn/W-term/actions/runs/41157390012) 通过（构建、启动冒烟、安装包、Rust 测试）。窗格拖拽、广播真实多会话、GitHub 更新升级与 Windows 安装器交互仍未在真机/真实网络验收。

## 1.0.21 macOS 独立窗口收回（2026-10-30）

- macOS 独立终端窗口新增“收回主窗口”：子窗口先反向 handoff 输出，再通过原生通道把连接 ID/快照交回主引擎；主工作区重新 attach 为新标签，不重连、不断线。
- 收回成功后子窗口关闭；主引擎拒绝或通道失败时子窗口重新接入会话并提示失败，不丢失终端。
- 原生主/子 Flutter 引擎通过 `dev.wterm/biometrics` 的 `attachTerminalWindow` 中继；Windows 独立窗口暂不提供收回。
- 验证：Flutter 全量 267 项通过（`build/flutter-tests-1.0.21.log`）；macOS 自签名构建通过；Windows/iOS 构建与 CI 结果见发布证据。收回交互未在真机点击验证。

## 1.0.20 macOS 终端输入法切换（2026-10-30）

- macOS 插件设置新增“终端自动切英文输入”（默认关闭）：终端获得焦点时通过 Carbon TIS 切到 ASCII 键盘布局，离开时恢复原输入法。
- 拆分为显式开关，避免影响其他应用或用户偏好；Windows/Linux 不显示该开关，仍使用系统输入法。
- 在线图标、目录上报、静默更新、自动同步、本地终端、证书等能力续用。
- 验证：Flutter 全量 267 项通过（`build/flutter-tests-1.0.20.log`）；macOS 自签名构建通过；Windows/iOS 构建与 CI 结果见发布证据。输入法切换未在真机交互验证。

## 1.0.19 在线图标与目录上报（2026-10-30）

- 主机图标支持 Iconify 在线搜索：选择在线 PNG 后保存为 `url:https://...`，仅允许 https；主机列表/编辑器在线图标加载失败回退默认图标；内置 59 项搜索保留。
- 终端菜单新增“启用目录上报”：向当前 bash/zsh 会话注入 OSC 7 提示符钩子，使文件面板可跟随目录；不修改 `.bashrc/.zshrc`，新会话需重新启用，fish/其他 shell 不支持。
- 验证：Flutter 全量 267 项通过（`build/flutter-tests-1.0.19.log`）；macOS/Windows 构建与 CI 结果见发布证据；在线图标网络搜索与 shell 注入未在真实环境验证。

## 1.0.18 静默更新与自动同步（2026-10-30）

- Windows 检查更新后可“下载并安装”：确认后校验 SHA256，启动 Inno Setup `/SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS`，应用退出并由安装器重启；macOS 仍下载并打开 DMG，iOS 仍不提供自动安装。
- 可选自动加密同步（默认关闭，设置菜单切换）：配置并初始化 GitHub 同步后最多每 15 分钟运行一次；存在待处理批次、未保存令牌或未初始化时跳过。
- 自动同步发现冲突只提示并提供“审阅”，绝不自动选择本机/远端版本；同步失败显示错误。
- 验证：Flutter 全量 263 项通过（`build/flutter-tests-1.0.18.log`）；macOS/Windows 构建与 CI 结果见发布证据；Windows 静默安装与自动同步未在真实 Windows/GitHub 环境执行。

## 1.0.17 桌面本地 Shell（2026-10-30）

- 设置菜单新增“本地终端”（macOS/Windows/Linux）：使用 flutter_pty 启动系统 shell（Windows `%COMSPEC%`，macOS/Linux `$SHELL` 登录模式），真实 PTY 支持交互程序、ANSI 与窗口缩放。
- 本地终端与 SSH 会话共用终端视图、命令历史、关键字高亮、任务通知与布局标签；不显示 SFTP 文件面板，远程监控/tmux/AI 工具在本地终端中提示不支持。
- 本地终端不写入布局恢复文件，退出即结束；不参与弹窗交接。
- 验证：Flutter 全量 261 项通过（`build/flutter-tests-1.0.17.log`）；macOS 自签名构建通过；Windows/iOS 构建与 CI 结果见发布证据。PTY 本地交互未在真实桌面自动化验证。

## 1.0.16 OpenSSH 证书认证（2026-10-30）

- 身份编辑与快速连接支持导入 OpenSSH 用户证书（`*-cert.pub`），与私钥合并加密保存；校验 PEM 边界与 32 KiB 上限。
- Rust 认证拆分私钥/证书，使用 russh `authenticate_openssh_cert`；先校验证书公钥与私钥匹配，再发起认证；公钥导出仅读取私钥部分。
- 无证书时保持原有公钥登录路径；RSA/Ed25519 等由 russh 处理。证书认证未与真实 CA/服务器互操作验证。
- 验证：Flutter 全量 261 项通过（`build/flutter-tests-1.0.16.log`）；Rust 证书拆分单元测试通过；macOS/Windows 构建与 CI 结果见发布证据。

## 1.0.15 在线片段市场（2026-10-30）

- 片段对话框新增“在线市场”标签：从仓库发布目录拉取 128 条分类命令，支持刷新、缓存离线读取、搜索和一键加入加密片段库。
- 远程目录校验：256 KiB 上限、最多 200 条、名称/分类长度、单行命令、拒绝重定向/命令替换/串联等高风险形式（放行常见 `2>/dev/null`、`</dev/null`）。
- 市场失败时显示错误并可重试，不阻塞“我的片段”和本地精选。
- 验证：Flutter 全量 259 项通过（`build/flutter-tests-1.0.15.log`）；macOS/Windows 构建与 CI 结果见发布证据；在线目录未在真实网络环境验证抓取。

## 1.0.14 关键字高亮与全局快捷键（2026-10-30）

- 终端关键字高亮：最多 20 个关键字，大小写不敏感、非重叠匹配、五种颜色，针对最近 3000 行缓冲；设置持久化，可在终端菜单开启与编辑。
- 原生全局显示快捷键，无需第三方插件：macOS `⌘⇧Space`、Windows `Ctrl+Alt+Space`；显示并聚焦主窗口。快捷键在托盘菜单中有说明；Linux 暂不支持。
- 修复第三方 hotkey 插件依赖 macOS Pod 导致离线构建失败的问题，改为 Carbon/Win32 原生实现。
- 验证：Flutter 全量 255 项通过（`build/flutter-tests-1.0.14.log`）；macOS 自签名构建通过；Windows CI 结果见发布证据。全局快捷键未在真实桌面按压验证。

## 1.0.13 系统通知与连接效率（2026-10-30）

- 任务完成通知升级为系统级：在长命令空闲完成时同时发送 macOS/iOS/Windows/Linux 系统通知（沿用任务通知插件开关），无权限或初始化失败时静默回退到应用内 SnackBar；Windows 安装器为快捷方式写入 AUMID 以支持 Toast。
- 主机列表多选新增“连接”：按选择顺序逐个打开快速连接对话框；同时新增设置菜单“临时终端”，直接唤起不落库的快速连接。
- 自动加密备份、CSV 密码导入、深链接、托盘、独立窗口等能力续用。
- 验证：Flutter 全量 252 项通过（`build/flutter-tests-1.0.13.log`）；macOS/Windows 构建与 CI 结果见发布证据；系统通知未在真机点击验证。

## 1.0.12 本机自动加密备份（2026-10-30）

- 本机自动备份：每次启动最多一次（24 小时间隔），保留最近 5 份加密 `.wterm-backup`，随机密钥保存在系统安全存储；保险库设置内可立即备份、查看时间/大小并恢复。
- 自动备份失败静默不阻塞工作区；自动备份密钥丢失时明确拒绝恢复，不尝试弱化加密。
- 验证：Flutter 全量 252 项通过（`build/flutter-tests-1.0.12.log`）；macOS/Windows 构建与 CI 结果见发布证据。

## 1.0.11 深链接快速连接（2026-10-30）

- 新增 `wterm://connect?host=...&port=...&username=...&name=...` 深链接：校验主机/端口/用户，唤起已预填的快速连接对话框，不自动连接。
- 深链接不接受密码/私钥参数；URL 中的额外凭据字段被忽略并仍需在对话框中输入。
- macOS/iOS 注册 `wterm` URL Scheme；Windows 安装器写入 HKCU `Software\Classes\wterm` 协议项（卸载清理）；便携版需手动注册。
- 应用启动时及运行中接收链接；工作区未就绪时保留待处理链接，已有连接进行中时提示稍后重试。
- 验证：Flutter 全量 250 项通过（`build/flutter-tests-deeplinks.log`）；Windows CI 41120348331 构建/冒烟/Rust 测试通过；macOS 自签名构建通过。深链接未在真实三端点击验证。

## 1.0.10 密码导入与桌面托盘（2026-10-30）

- CSV 密码列导入：`password/passwd/密码` 表头自动识别，导入时创建加密密码身份并绑定主机；密码不写入标签/分组，也不显示在导入预览。无身份库的连接继续只导入主机。
- 修复带密码列 CSV 的列回退：缺少 `group/tags` 表头时不再把密码列误当作分组或标签。
- 桌面托盘/菜单栏：显示/聚焦主窗口、新建连接（唤起快速连接）、退出 W Term；Windows 使用 ICO，macOS 使用 PNG；托盘不可用时静默跳过。
- 验证：Flutter 全量 247 项通过（`build/flutter-tests-tray.log`）；macOS 自签名构建通过；Windows CI 41115977184 构建/冒烟/Rust 测试通过。托盘与 Windows 多窗口未在真实桌面交互验证。

## 1.0.9 Windows 独立终端窗口（2026-10-30）

- Windows 独立窗口：`desktop_multi_window` 创建新 Flutter 引擎，传入连接 ID、主机、用户和滚屏快照；SSH 输出仍由 Rust handoff 交接，不重连。
- Windows 子引擎插件：在 runner 中注册 `DesktopMultiWindowSetWindowCreatedCallback` 并为每个新窗口注册全部生成插件；关闭按钮使用 `window_manager` 关闭窗口，`WindowListener` 在窗口关闭时断开该会话。
- 主窗口/子窗口初始化解耦：普通窗口没有多窗口定义时仍进入工作区；Windows 独立窗口无法建立时回退主窗口重新接入。
- 验证：Windows CI 41111237179 构建、启动冒烟、Rust 测试通过；macOS 自签名构建通过。Windows 多窗口的实际交互未在 Windows 桌面验证。

## 1.0.8 独立终端窗口与更新校验（2026-10-30）

- macOS 独立终端窗口：标签右键“在新窗口打开”把活动 SSH 会话交给第二个 Flutter 引擎；Rust 输出订阅通过 handoff 版本交接，不重连、不中断连接；滚屏快照随 payload 恢复。
- 修复关闭已交接会话时输出订阅等待确认导致的挂起：先断开 Rust 通道再取消 Dart 输出订阅；真实 detach 桥接测试 30 秒内通过。
- 独立窗口“断开并关闭”会结束自己的 SSH 会话；失败时主窗口自动重新接回并保留终端。
- 更新安装包下载后校验 GitHub Release 的 `SHA256SUMS.txt`，校验缺失/不匹配时拒绝打开。
- PDF、视频、音频、Office 文件选中预览时下载到临时文件并用系统应用打开，iOS 走系统分享。
- 验证：Flutter 全量 246 项通过（含独立窗口 payload），真实 detach 桥接测试通过；三端构建与 Windows CI 结果见发布证据。

## 1.0.7 ZMODEM、Excel 与效率补充（2026-10-30）

- ZMODEM 文件传输：使用 xterm ZModemMux 复用 SSH 字节流，支持远端 `sz` 接收（保存/分享）和 `rz` 发送（选择本地文件），菜单入口与说明；实际远端 lrzsz 互操作仍待真机验证。
- Excel `.xlsx` 导入：内置 ZIP/XML 解析共享字符串和首个工作表，转换为 CSV 主机表；支持表头别名、分组和端口。
- 精选片段扩展到 103 条（系统、网络、容器、日志、进程、包管理、Git、服务、证书等），保持只读/诊断为主。
- 命令历史新增主机下拉与今天/近 7 天/近 30 天/自定义日期筛选。
- 验证：Flutter 全量 243 项通过（`build/flutter-tests-1.0.7.log`）；三端构建与 Windows CI 结果见发布证据。

## 1.0.6 AI 流式、通知与终端增强（2026-10-30）

- AI 助手：OpenAI 兼容 SSE 流式输出，增量显示；支持 `run_command` 工具自动多轮（最多 4 轮），只读命令按权限执行，其余命令仍逐条确认；工具结果回填对话并显示在聊天中。
- 任务完成通知插件：长命令输出停止后提示完成并可定位标签；编辑器、分页器、`tail -f`、远程 shell 等交互命令排除；可在插件设置关闭。
- tmux：对话框每 5 秒自动刷新会话/窗口状态，支持勾选批量结束。
- 系统监控：进程按 CPU/内存重新排序、关键字筛选、确认后向指定 PID 发送 SIGTERM；端口页支持筛选。
- 终端：macOS `⌘`、Windows/Linux `Ctrl` + 点击终端内的 http/https 链接直接打开；仍缺自动下划线绘制。
- 验证：Flutter 全量 242 项通过（`build/flutter-tests-1.0.6.log`）；三端构建与 Windows CI 结果见发布证据。

## 1.0.5 主题、补全与监控增强（2026-10-30）

- 自定义终端主题编辑器：16 色 + 背景/前景/光标/选区，HSV 取色、内置配色起点、持久化；7 套内置配色与 8 套皮肤续用。
- 终端效率：选中即复制开关；右键菜单新增存为命令片段、分享终端为图片、预览选中文件、打开选中链接。
- 工作区：F11/设置菜单聚焦模式隐藏侧栏、标签栏和文件面板；标签右键可定位当前连接的主机；主机图标改为可搜索的 59 项图标库。
- SFTP：多选可包含目录并递归下载，跳过符号链接、1 万文件保护、跳过不安全路径名；iOS 批量分享仍只支持文件。
- 插件：命令补全基于内置 git/docker/compose/kubectl/systemd/包管理器等命令表，在终端底部显示可点击参数提示；可在插件设置关闭。
- 导入与命令条：新增 Xshell `.xsh` 与 `.xts` 备份导入（ZIP 中央目录解析、目录即分组、忽略加密密码）；固定命令自动绑定当前主机并只在该主机的命令条显示。
- 系统监控：每 5 秒采样，保留最近 5 分钟延迟历史；新增资源页展示 CPU/内存百分比折线与 60 点历史。
- 验证：Flutter 全量 237 项通过（`build/flutter-tests-1.0.5-final.log`）；三端构建与 Windows CI 结果见发布证据。

## 1.0.4 预览、分享与更新增强（2026-10-30）

- 文件预览插件：选中远程路径后预览文本或图片，可在插件设置关闭；缺自动下划线点击和媒体/PDF。
- iOS 多选批量下载：下载到临时目录后一次系统分享；桌面仍选择目录批量下载。
- 系统监控新增 10 次 SSH 往返延迟采样与折线/极值；终端工具栏显示活动会话延迟。
- 选中 http/https 链接后可从右键菜单打开。
- 更新检查可选择下载对应 DMG/EXE 并调用系统打开；仍不自动安装或重启。

## 1.0.3 外观、AI 与效率补充（2026-10-30）

- 多 AI 环境：可保存并切换多个 OpenAI 兼容配置，API Key 存系统安全存储；支持启动/手动更新检查并打开 Release。
- 8 套内置渐变皮肤，联动界面明暗和终端配色；自定义皮肤按用户要求不实现。
- 活动终端工具栏显示 SSH 命令往返延迟；续用 1.0.2 的监控、tmux、插件、导入、SFTP 跟随/批量下载、主题字体、片段市场与固定命令条。

## 1.0.2 Cloud Term 功能扩展（2026-10-30）

- 终端 AI 助手：OpenAI 兼容接口、终端上下文、API Key 安全存储、命令权限（每次询问/只读自动/完全访问）、发送到终端或独立 SSH 通道执行；当前为单环境、非流式。
- 插件开关：JSON 格式化与 IP 归属查询可在设置中启停；IP 查询调用第三方接口并显示国家/城市/运营商；命令补全、文件预览、任务通知仍未实现。
- 主机导入：CSV/TSV、PuTTY `.reg`、SecureCRT/MobaXterm `.ini`；缺 Xshell/Excel 和逐行密码导入。
- 外观：7 套终端配色、跟随系统/深/浅界面主题、界面/终端/CJK 字体和字号持久化；缺内置皮肤和自定义主题编辑器。
- 片段：内置 32 条官方精选命令可搜索并加入加密库；固定命令条跨会话持久化，支持一键发送和取消固定。
- 终端：分享终端视图为 PNG、选中 JSON 格式化、全选复制、打开文件面板；缺模板/行号/水印。
- SFTP：解析 OSC 7 跟随终端目录；桌面多选批量下载到目录、同名自动改名；缺自动配置 PROMPT_COMMAND、ZMODEM 和 iOS 目录批量下载。
- 验证：本批复用 1.0.2 的 219 项 Flutter、118/19/7 Rust 与保险库桥接结果，并新增主题/皮肤/更新/AI 配置测试；本轮构建与 Windows CI 结果见日志/产物。真实设备交互仍未验收。

## 1.0.1 Windows 字体、安装包、DMG 与图标（2026-10-30）

- Windows 界面主题与终端文字统一使用 Microsoft YaHei（终端回退 Cascadia Mono/Consolas/monospace）；Apple 保持 Menlo。
- 新应用图标：深青渐变圆角方形 + 终端提示符 + 安全节点；已生成 iOS/macOS 全尺寸 PNG 和 Windows 256 ICO。
- Windows 安装程序：新增 `installer/wterm.iss`（Inno Setup，按用户安装到 `%LOCALAPPDATA%`，含开始菜单/可选桌面快捷方式），CI 构建安装包并校验 exe 版本。
- macOS DMG：新增 `scripts/package-macos-dmg.sh`，把自签名 App、Applications 链接和 LICENSE 打成 UDZO DMG，可用同一签名身份签署 DMG。
- 新增 [CLOUDTERM_FEATURE_AUDIT.md](CLOUDTERM_FEATURE_AUDIT.md)，按公开 Cloud Term 指南逐项标注已有/部分/缺失；排除自定义皮肤和彩蛋，但列出其余全部差距。
- 新增连接启动命令与环境变量：主机编辑器可配置单行启动命令和最多 64 条 `KEY=VALUE`；连接成功后以行首空格执行/导出，避免污染 shell 历史，值使用 shell 单引号转义。环境注入暂用 `export` 回落，尚未使用 SSH env 请求。
- 新增服务器 Wiki、连接图标、主机 Shift/Ctrl 批量收藏/删除、标签关闭左侧/右侧/已断开、命令历史（本地保存、搜索、复制、清空）。
- 新增独立 SSH 通道远端命令与系统监控面板（概览/进程/端口/Docker/tmux 原始输出）和 tmux 会话管理（列表/新建/进入/分离/重命名/结束），限制命令 16 KiB、输出 1 MiB、30 秒超时。
- 验证：Flutter 全量 204 项、Rust 118 项通过；macOS 1.0.1 自签名与 DMG 构建成功；iOS 1.0.1 IPA 构建成功；Windows CI 的安装说明、exe 启动冒烟和 Inno Setup 安装包构建成功。真实 Windows 输入、安装和雅黑显示仍需人工验收。

## 1.0.0 三端构建（2026-10-30）

- 版本号统一：`pubspec.yaml` 为 `1.0.0+53`；macOS/iOS 的短版本/构建号为 `1.0.0 (53)`，Windows Runner 资源由 Flutter 注入并校验为 `1.0.0 (53)`。
- 范围：P1 连接闭环、MFA/代理/跳板/三类转发、P1.5-A/B 标签与分屏、P1.5-D 广播输入、P1.5-E 快捷键/终端选择器、P1.5-F 原位重连/布局恢复、macOS 关窗保活、MIT 协议。
- Windows：`.github/workflows/windows.yml` 在 Windows runner 上构建 Release；使用 runner 自带 OpenSSL 并把 `libcrypto`/`libssl` DLL 放入产物；校验 exe 版本；产物以 Actions artifact 为准。macOS 本机不能直接编译 Windows。
- 仍未完成/未验收：P1.5-C 的独立弹出/拖出窗口与跨窗口迁移（当前单 Flutter 引擎 + 单输出订阅架构无法安全迁移活动 SSH 会话）；P2 的真实 Apple 设备、Touch ID/Face ID、真实 GitHub 双设备、弱网/后台和四周日用验收；Windows 安装包/实际运行输入未人工验收。不得把本次构建称为已验收的日用 V1.0。
- 发布证据：Flutter 203 项、Rust 118/19/7 项、Apple 双端签名/未签名构建；GitHub Actions `Windows preview` 41050390017 构建、版本校验、Rust 测试与 artifact 上传均通过。发布包位于 `build/release-1.0.0/`：`wterm-macos-1.0.0-53.zip`、`wterm-ios-1.0.0-53-unsigned.ipa`、`wterm-windows-1.0.0-53.zip`、`SHA256SUMS.txt`。

## 断线窗格手动重连（2026-10-30）

- 已断开的终端工具栏和窗格菜单显示“重新连接”；使用原保存主机配置和身份重新建立连接，成功后替换原窗格会话，保留标签、分屏结构与比例、自定义标签名，不需要重新创建标签。
- 服务器指纹变化仍会阻断认证；MFA/仅交互式身份仍按原流程询问。临时连接不保存凭据，提示改用“新建连接”，不自动重放密码。
- **布局恢复**：标签/分屏结构、比例、标签名和当前标签写入应用支持目录的 `workspace-layout.json`（仅主机 ID/地址/用户名，不含密码或私钥）。重启后恢复为已断开的占位窗格，逐个“重新连接”即可回到原布局；含临时连接的标签不写入，避免下次恢复后误连到错误目标。
- **macOS 保活**：关闭最后一个窗口不再退出进程，窗口隐藏、SSH 会话保持；点击 Dock 图标重新显示同一窗口。仍可通过应用菜单“退出”结束进程。没有实现独立弹出窗口或跨窗口迁移。
- 限制：没有自动重连、退避重试或网络恢复监听；布局文件不包含凭据，不会自动重放认证；弹出/拖出独立窗口仍受当前单 Flutter 引擎架构限制，尚未实现。连接失败时旧窗格保持断开状态。
- 验证：Flutter 全量 **203 项**（新增离线占位会话与布局 JSON 往返）、Flutter analyze 与定向布局测试通过；Rust 核心 118/19/7 项沿用 0.1.50 本轮代码（0.1.51 未改 Rust）。**布局文件真实重启恢复、macOS 关窗保活和原位重连仍需签名设备手动复核。**
- 产物：macOS 自签名 Release **0.1.51 (52)**，严格签名通过；iOS 未签名 Release IPA **0.1.51 (52)**，ZIP 完整性通过；Windows 版本资源已改为与 Apple 相同的“短版本 (构建号)”，最终 Windows 产物以 CI 为准。

## 广播输入、快捷键与终端选择器（2026-10-30）

- **广播输入**：终端工具栏“广播输入”默认关闭，可明确选择“当前标签内广播”或“全部已连接会话”；全部会话会先确认。标题持续显示“广播 N”并使用醒目底色；断线会话自动从目标剔除，关闭广播立即恢复单会话输入。移动端辅助键、粘贴和命令片段都走同一广播路径。
- **快捷键**（终端聚焦时）：macOS/iOS 外接键盘 `Cmd+T` 新建连接、`Cmd+W` 关闭当前标签、`Cmd+1..9` 切换标签、`Cmd+Shift+[`/`]` 前后切换、`Cmd+Shift+O` 打开终端选择器；Windows/Linux 使用 `Ctrl+Shift` 组合，避免覆盖终端 `Ctrl+W` 等编辑键。搜索仍为 `Cmd+F`/`Ctrl+Shift+F`。
- **已打开终端选择器**：设置菜单新增“已打开终端”，列出主机、所属标签、连接状态，选择后切到对应标签并聚焦该窗格。
- **Windows 构建**：Windows 目标改用 `bundled-sqlcipher-vendored-openssl`，避免依赖主机 OpenSSL；Apple 目标仍使用原 SQLCipher 构建。Windows CI 在 `.github/workflows/windows.yml` 中编译并运行 Rust 测试，结果以 Actions 为准。
- 验证：Flutter 全量 **200 项**、Rust **118 项**普通测试、1 项保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查无问题。真实键盘组合、触控辅助键和广播目标仍需签名设备验收。
- 产物：macOS 自签名 Release **0.1.50 (51)**，严格签名身份仍为 `W Term Vault Code Signing`；iOS 未签名 Release IPA **0.1.50 (51)**，ZIP 完整性、iPhoneOS 平台标志、包内原生库与构建目录 SHA256 一致，均晚于本轮源码。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.50-51-unsigned.ipa`。

## 标签拖动、右键菜单与双/四分屏（2026-10-30）

- **拖动分屏**：整张标签（左侧排序手柄除外）都可拖动，拖动时经过窗格显示高亮；落点按窗格最近边缘决定上下左右，不再只有窄边缘条可接收。拖到另一个标签上可直接把整棵窗格树合并过去；把当前标签拖到自己的窗格时，改为选择另一个已打开会话分屏，避免把标签与自身合并。
- **标签菜单**：右键（触屏长按）标签打开菜单，包含重命名、分屏子菜单、拆回当前窗格、关闭当前窗格、关闭标签、关闭其他标签、新建连接。分屏子菜单提供左右双分屏、上下双分屏与四宫格分屏。
- **四宫格**：从其他标签选择缺少的已打开会话（已有 2/3 个窗格时自动补足到 4 个），将当前标签按 2×2 重排；会话只移动视图，不重连、不复制终端缓冲区。
- 验证：Flutter 全量 **199 项**、Rust **118 项**、19 项 fixture、7 项真实桥接、1 项保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查无问题。**真实鼠标/触控拖动、右键菜单位置与四宫格选择仍需要在签名设备手动复核**。
- 产物：macOS 自签名 Release **0.1.49 (50)**，`codesign --verify --deep --strict` 通过；iOS 未签名 Release IPA **0.1.49 (50)**，ZIP 完整性、iPhoneOS 平台标志、包内原生库与构建目录一致，Dart Framework/原生库均晚于源码。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.49-50-unsigned.ipa`。
- Windows：已加入 `windows/` Runner 与 `.github/workflows/windows.yml`，由 Windows CI 编译；macOS 主机不能直接产出或验证 Windows 二进制，结果以 CI 产物为准（当前轮次见 Actions 记录）。

## 标签关闭、面板与解锁体验修复（2026-10-30）

- **关闭标签**：先移除该标签的视图/标签并从工作区状态移除其会话，再按会话关闭 SSH；关闭一个标签不会再触发其他标签的视图重建或断链。确认框列出将断开的 `用户名@主机`。新增真实 fixture：同时打开两个会话，关闭其一后另一终端仍能输出。
- **左侧栏**：可拖动分隔条调宽（200–480），可收起为 48px 窄栏；窄栏保留展开主机列表、新建连接、设置菜单和锁定按钮。左下角设置项（片段、同步、代理、保险库、指纹、锁定）收进“设置与工具”弹出菜单，不再占用侧栏一半高度。
- **右侧文件面板**：可拖动调宽（240–560）；收起后保留显示文件、上传文件、刷新列表三个小按钮，终端区域占用剩余空间；窄屏仍用整页切换。
- **启动自动生物识别**：检测到保险库已启用 Touch ID/Face ID 时，首帧后自动调用系统认证，不再需要手动点按钮；取消后不循环重试，主密码入口保留。
- **iOS 遮罩**：锁屏状态不再叠加隐私遮罩；Face ID/Touch ID 系统弹窗期间不触发遮罩；成功解锁立即清除 `hidden` 与全局遮罩，`resumed` 也统一清除，避免解锁后残留 1–2 秒。
- 验证：Flutter 全量 197 项、Rust 118 项、19 项 fixture（新增独立会话关闭回归）、7 项真实桥接、1 项保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查无问题。**自动生物识别的真实弹窗、iOS 后台/解锁遮罩残留与面板拖动手势仍需要在签名真机复核**，自动化只能验证状态和布局逻辑。
- 产物：macOS 自签名 Release **0.1.48 (49)**，`codesign --verify --deep --strict` 通过，签名身份仍为 **W Term Vault Code Signing**；iOS 未签名 Release IPA **0.1.48 (49)**，ZIP 完整性、iPhoneOS 平台标志、包内原生库与构建目录字节一致，Dart Framework 与 `wterm_core` 均晚于本轮源码。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.48-49-unsigned.ipa`；未安装或启动业务 App。

## 标签、会话视图分离与分屏 P1.5-A/B（2026-10-28）

- 新增 `TerminalSession` 持有 xterm 模型、SSH 输出/ACK、输入队列、resize 与结束状态；`TerminalPane` 只是可移动视图。切换标签、重排或移动窗格不再断链，终端缓冲保留。关闭标签/窗格或工作区销毁才释放会话与转发/SFTP 资源。
- 标签支持拖动排序、双击/长按重命名、关闭；每个标签独立窗格树，标签显示窗格数量。关闭标签会断开其中全部会话。
- 窗格支持水平/垂直/嵌套分屏，分隔条调整比例，点击切换焦点（主色细线标识活动窗格），窗格菜单可拆回标签或关闭窗格。分屏从其他已打开会话中选择并移动，不复制终端/cwd。
- 标签栏“拖到窗格边缘分屏”手柄可拖到窗格四边，显示落点高亮；松开后合并整个标签树，源标签移除。
- 标签工具栏对当前活动窗格提供 SFTP/端口转发；小窗格工具栏自动折叠到菜单，避免分屏后溢出。
- 已知边界：尚未实现弹窗独立窗口/保活收回（P1.5-C）、广播输入（D）、基础全局快捷键/统一选择器（E）、手动重连/布局保存恢复（F）；移动窗格时终端缓冲保留，但选中区/滚动位置可能重置；分屏选择移动现有会话，不提供“分屏时新建连接”。iOS 后台仍断开 SSH。
- 验证：新增布局模型单测 4 项（会话收集/四边插入/嵌套/移除折叠）；完整 Flutter 196 项测试、静态检查、macOS 自签名与 iOS 未签名 IPA 构建见下方产物。**未在模拟器/真机实际操作连接后的标签拖动、分屏点击和拖拽落点**；真实手势、键盘焦点与多窗验收仍待人工完成，不能据此宣称 P1.5 整体完成。
- 产物：macOS 自签名 Release **0.1.47 (48)**，`codesign --verify --deep --strict` 通过；iOS 未签名 Release IPA **0.1.47 (48)**，ZIP 完整性、iPhoneOS 平台标志、包内原生库与构建目录字节一致；Dart Framework 晚于本轮源码。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.47-48-unsigned.ipa`；未安装或启动业务 App。

## 远程/动态转发与保存规则 P1-C（2026-10-28）

- 会话“端口转发”统一支持本地 -L、远程 -R 和动态 SOCKS5 -D。本地监听默认 `127.0.0.1`，目标由 SSH 服务器连接；远程在 SSH 服务器监听、目标由本机连接；动态在本机提供无认证 SOCKS5（仅 CONNECT/TCP），客户端自选目标。监听地址不再局限于回环；非回环必须勾选确认，启动已保存的非回环规则会再次确认。
- 远程 -R 通过服务器 `tcpip-forward` 建立监听，服务器回传的 `forwarded-tcpip` 通道由客户端连接本机目标；停止时取消远端监听、中止活动中继；服务器拒绝、端口冲突和连接错误显示在规则上。
- 当前会话最多 8 条活动转发，每条最多 32 个并发连接，目标连接 15 秒超时。断开会话、上游中断、锁库或工作区销毁会停止全部监听并清理活动中继；停止后本地端口可重新绑定。
- 规则按主机保存在本机 SQLCipher（最多 64 条），支持名称、类型、监听/目标、搜索、编辑、删除和手动启动/停止；保存规则不自动启动，不进入 GitHub 同步，也不由当前业务恢复导入。临时连接不显示规则保存入口。
- 验证：118 项普通 Rust 测试、18 项 ignored 真实 fixture（新增本地/远程/动态往返、端口冲突、远端取消、断链清理）、7 项真实 SSH 桥接（转发×3、MFA×2、代理、跳板路线）及 1 项真实保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查通过；192 项 Flutter 全量测试通过。
- 产物：macOS 自签名 Release **0.1.46 (47)**，`codesign --verify --deep --strict` 通过，签名身份仍为 **W Term Vault Code Signing**；iOS 未签名 Release IPA **0.1.46 (47)**，ZIP 完整性、iPhoneOS 平台标志、包内 `wterm_core` 与构建目录字节一致，原生库包含 `start_forward`、`forward_save_rule` 等新接口。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.46-47-unsigned.ipa`；未安装或启动业务 App。
- 限制：真实 OpenSSH 转发/GatewayPorts、签名真机、弱网与端口压力仍待验收；动态 SOCKS5 无认证、仅 TCP；规则不跨设备同步；未实现自动启动/保活、Web 网关转发、UDP/VPN 和 ZMODEM（后者属暂停的 P5）。

## 持久交互式身份、命名代理与分层测试 P1-B（2026-10-28）

- 身份新增“仅交互式”：只保存名称和用户名，不保存密码/私钥/口令。每次连接（包括跳板）由服务器在打开终端前询问，锁定重开或重新连接会重新询问；回答不落库、不同步、不自动重放。入口：身份与密钥 → 添加/编辑身份 → 仅交互式。
- 连接代理新增设备本地命名 HTTP CONNECT/SOCKS5 配置：名称、端点、可选用户名密码；读取只返回“密码已保存”，修改端点/用户名后必须重新输入。默认代理保留为“继承”目标，旧全局设置无需迁移。
- 主机编辑器新增“连接代理（仅第一跳）”：继承默认、直连或指定命名代理。指定的命名代理在此设备缺失时拒绝连接，不回退默认或直连；代理只作用于直连第一跳。删除仍被主机使用的代理会被阻止；失效主机绑定会在后续代理操作中清理。
- 分层连通测试：分别显示代理 TCP 可达、代理认证通过、目标 TCP 可达；支持默认、指定、草稿和全部代理顺序测试，目标可留空只测 TCP，HTTP 为 8+10 秒上限，不发送 SSH 凭证。
- 安全与范围：命名代理与主机绑定只在本机 SQLCipher 中保存，不进入 GitHub 同步快照，也不由当前业务记录恢复导入；恢复后需重新配置。代理失败不回退直连，显式直连是唯一绕过方式。加密库文件中检查不出现代理密码明文。
- 验证：118 项普通 Rust 测试、15 项 ignored 真实 fixture（新增持久交互式身份锁定重开后再认证）、5 项真实 SSH 桥接（转发、MFA×2、代理、跳板路线）及 1 项真实保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查通过；188 项 Flutter 全量测试通过。
- 产物：macOS 自签名 Release **0.1.45 (46)**，`codesign --verify --deep --strict` 通过，签名身份仍为 **W Term Vault Code Signing**；iOS 未签名 Release IPA **0.1.45 (46)**，ZIP 完整性、iPhoneOS 平台标志、包内 `wterm_core` 与构建目录字节一致，原生库包含 `proxy_test_draft` 等新接口。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.45-46-unsigned.ipa`；未安装或启动业务 App。
- 限制：真实代理产品、真实 OpenSSH/PAM/TOTP、企业认证、弱网和签名真机仍待验收；命名代理不跨设备同步；无 HTTPS/Digest/NTLM/GSSAPI/SOCKS4/UDP/系统代理自动发现；全部代理测试为顺序执行。

## 多级跳板 P1-A（2026-10-28）

- 主机编辑器新增“跳板路线”：添加、上移、下移、移除已保存主机，顺序即连接顺序，最多 4 台跳板。跳板主机必须已有保存身份；目标仍可使用保存身份或临时凭证。删除仍被引用的跳板会列出依赖主机并阻止；删除文件夹同样受核心校验保护。入口：主机菜单 → 编辑 → 跳板路线。详见 [SSH_ROUTES.md](SSH_ROUTES.md)。
- 连接按“第 x/y 跳”显示进度。每跳独立核对 SHA256 指纹：首跳沿用 `host:port` 信任键，后续跳使用“跳板端点 > … > 当前端点”的路线作用域键，不自动复用直连或另一路线的信任。指纹获准后才认证，每跳支持多轮 keyboard-interactive/MFA；跳板只认证，不申请 PTY/Shell，只有目标建立终端。
- 第一跳沿用本机全局 HTTP CONNECT/SOCKS5 代理；后续跳在上一跳已认证传输上打开 `direct-tcpip` 通道。通道拒绝、上游断开或目标不可达直接报错，不回退直连；不执行本地 `ssh`/ProxyCommand。
- 探测接受 operation id，可在 TCP/代理/SSH 握手或跳板通道建立阶段即时取消（早于注册的取消也会生效）。每个 Pending/Live 记录父连接；断开任一跳、取消、120 秒未批准、保险库锁定、iOS 后台和工作区销毁都会级联清理整条链。
- 数据与引用：Host 新增可选 `jumpHostIds`；Rust 在单主机保存、整表写入、文件夹删除和备份恢复时校验最多 4 台、缺失、自引用、重复和循环。备份恢复为新主机 ID 并重映射路线，引用不在备份内则拒绝。同步将跳板主机设为仅本机时排除依赖它的主机；远端删除或悬空引用进入冲突审阅或阻止发布。空路线不写出该字段，含路线的数据旧版会拒绝而非静默丢弃。
- 验证：112 项普通 Rust 测试、14 项 ignored 真实 fixture（新增双跳终端、第二跳错误指纹、跳板拒绝时不回退直连、父链断开级联清理、握手即时取消、跳板 MFA 不创建终端）、4 项真实 SSH 桥接（转发、MFA、代理、两台跳板到目标的三层路线含逐跳错误密码）及 1 项真实保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查通过；184 项 Flutter 全量测试通过。
- 产物：macOS 自签名 Release **0.1.44 (45)**，`codesign --verify --deep --strict` 通过，签名身份仍为 **W Term Vault Code Signing**；iOS 未签名 Release IPA **0.1.44 (45)**，ZIP 完整性、iPhoneOS 平台标志、包内 `wterm_core` 与构建目录字节一致。产物位于 `build/macos-signed/Build/Products/Release/W Term.app` 和 `build/ios/wterm-ios-0.1.44-45-unsigned.ipa`；未安装或启动业务 App。
- 未验收：真实 OpenSSH 多跳、PAM/TOTP、真实网络弱网/上游中断、签名真机多跳输入与取消。跳板必须使用已保存身份，尚无逐跳临时凭证；命名/逐主机代理、远程/动态转发仍属 P1-B/P1-C。

## 日常终端工作流优先级纠正（2026-10-24，仅规划）

- 用户指出分屏、弹出窗口、广播输入、多标签拖动分屏是基本使用能力。前一版虽有条目却全部排P4、晚于Windows，优先级不合理；203条需求索引和文档校验通过不表示日常功能齐全或已实现。
- 新增P1.5，位于P1连接闭环后、P2 Apple V1.0验收及Windows前：先会话/视图分离，再多标签拖动/嵌套分屏、macOS弹窗/保活迁移收回、明确目标广播、基础搜索/快捷键/重连/布局恢复。加入按打开/组织/输入/迁移/断线/关闭的日用组合清单；P4仅保留效率增强。
- 这些能力当前仍为未实现或部分实现，不因改优先级变成完成；iPad/iPhone按平台验收，不虚称桌面多窗等价。SFTP暂停不变，本次仍只改文档，不编译、不实施业务功能。下方同日早先规划中与此冲突的排期以本节及最新ROADMAP为准。

## Cloud Term对标计划补充（2026-10-24，仅文档）

- 重读交接文档、当前路线及指南完整正文，核对工作区与主机/代理/同步模型；保留全部原有未提交、未跟踪成果。更新[对标计划](CLOUDTERM_PLAN.md)与[执行路线](ROADMAP.md)，修正交接入口中的旧规划摘要。
- 公开研究覆盖8个内容页、24个日志章节、3个匿名资源目录和发布清单。日志HTML仍为0.3.3，发布清单已为0.3.5（2026-10-23）；补充云主题/鼠标包、公开资源目录、数字提示、现有终端选择器及Redis分组REPL，保留旧编号后共203条跟踪项。资源包/图片未全部验证，主题包样本HEAD遭TLS失败，不能视作格式或下载实测。
- 下一批仍为多级跳板/逐跳指纹与MFA，随批完成取消和整链资源清理；再补认证/代理缺口、远程/动态转发与规则保存。Apple真实验收先于Windows；SFTP仍暂停，P5只是待恢复授权的候选阶段；账号/组织/托管Web单独立项。
- 本次不修改业务代码、不升级版本、不运行业务测试/构建、不安装/启动应用、不访问真实保险库/SSH/GitHub或提交/推送。历史自动化和产物证据仍属下方原交付记录，不因文档更新重新计为通过。

## SSH 连接代理（2026-10-09）

- 左侧增加“连接代理”，支持 HTTP CONNECT / SOCKS5 和可选用户名密码认证。本机保存一次后，新建及已保存主机连接共用；已有会话不变，GitHub 不使用该代理。设置/密码保存在 SQLCipher 元数据中，不进入同步快照；更换地址、协议、端口或用户名时不自动复用旧密码。详见 [SSH_PROXY.md](SSH_PROXY.md)。
- 目标域名交由代理解析，支持 IPv4/IPv6；失败不回退直连。代理隧道后仍在同一 SSH 传输核验指纹，再进行 SSH 认证。限制协商时间、响应大小和凭证长度，拒绝认证降级、无效响应及地址注入；读取 HTTP 响应不吞掉紧随其后的 SSH banner。完整侧栏在低高度窗口可滚动，保留主机列表空间。
- 109 项普通 Rust 测试（108 项全量 + 后补取消测试）、10 项协议/独立加密 fixture、22 项相关 Flutter 测试及 4 项真实桥接（保险库、转发、交互式认证、代理）通过；Rust 格式/Clippy、Flutter 静态检查通过。代理桥接实际验证两种认证、错误密码拒绝、配置锁定重开、域名交由代理处理、错误指纹阻断和终端往返。
- macOS 自签名 Release 和 iOS 未签名 Release IPA 均已完成，核对 **0.1.43 (44)**、macOS 完整签名、两端包内最新代理核心、完整源码依赖、iPhoneOS 原生库、IPA 完整性及原生库字节一致；沿用用户 **W Term Vault Code Signing** 身份和原脚本。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.43-44-unsigned.ipa`。
- 真实代理产品、签名设备网络切换/后台取消仍待验收；当前为本机全局代理，不含逐主机代理配置、TLS 代理或企业认证。没有连接用户真实服务器、读取用户保险库、安装或启动业务 App。后续推进多级跳板与逐跳指纹校验，SFTP 新功能继续暂停。

## SSH 交互式认证与 MFA（2026-10-09）

- 已保存密码/私钥认证后，服务器要求 keyboard-interactive 时可继续多轮问答；纯交互式可从新建连接留空密码临时连接。显示服务器标题/说明与逐项 echo 标记，零输入轮次显式确认。回答不保存、不同步、不自动重放，认证结束自动关闭问题窗口。详见 [SSH_INTERACTIVE_AUTH.md](SSH_INTERACTIVE_AUTH.md)。
- 保持原连接指纹审批，不重新建链。问题绑定连接及随机轮次 ID，限制轮数、字段数、文本/回答长度及网络/用户等待超时；拒绝过期和重复回答，取消/错误清理登记并断开。初始凭证发送后尽早清除本层副本，完整认证和终端启动后才登记可用会话。
- 新增核心状态测试、本地真实 SSH 协议测试、5 项 Flutter 测试及实际交互式桥接测试。102 项普通 Rust 测试、10 项 SSH/SFTP/转发/独立加密 fixture、16 项相关 Flutter 回归及 3 项真实桥接（保险库、转发、交互式认证）通过；Rust 格式/Clippy 与 Flutter 静态检查通过。
- macOS 自签名 Release 与 iOS 未签名 Release IPA 构建成功，核对 **0.1.42 (43)**、macOS 完整签名、两端包内最新问答实现、完整源码依赖、iPhoneOS 原生库、IPA 完整性及原生库字节一致。沿用用户 **W Term Vault Code Signing** 身份和既有脚本。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.42-43-unsigned.ipa`；没有安装或启动业务 App。
- 真实 OpenSSH/PAM/TOTP、签名 macOS/iOS 输入及后台取消仍待验收；纯交互式持久主机模式尚未接入。后续推进多级跳板/连接代理，SFTP 新功能继续暂停。没有连接用户真实服务器或访问用户保险库。

## 仓库断开与更换（2026-10-08）

- 新增“断开 / 更换同步仓库”：显示旧目标、恢复/历史密钥边界、勾选确认及输入“断开”。成功后清空旧设置和临时凭证，可设置另一仓库并创建或接入；取消不修改数据。见 [SYNC_DISCONNECT.md](SYNC_DISCONNECT.md)。
- 核心在单一 SQLCipher 事务核对预览版本、待处理状态，保留业务及仅本机依赖闭包，移除本机仓库令牌、同步检查点、绑定、回执与密钥历史。所有未决批次/发件箱/发布日志/候选/冲突阻断；未知元数据拒绝。没有网络调用，不删除 GitHub 数据或撤销令牌授权。
- 新增独立本机范围元数据；初始化新空间、重新接入旧空间及重新生成未确认恢复码时保留规则，修复 0.1.40 的恢复码重建会重置范围的问题。当前恢复码不等于全部旧密钥备份，备份恢复界面不会自动恢复同步密钥历史。
- 新增 5 项 Rust 流程测试、4 项 UI 测试，101 项普通 Rust 测试、30 项同步 UI 回归、1 项真实 Dart/Rust 保险库桥接（含已配置仓库断开成功、错误确认拒绝及清除后重配）通过；Rust 格式/Clippy 与 Flutter 静态检查通过。9 项依赖独立 SSH/SFTP/加密 fixture 的测试未重跑，相关协议未修改。
- macOS 自签名 Release 与 iOS 未签名 Release IPA 构建成功，核对 **0.1.41 (42)**、完整 macOS 签名、包内最新断开/范围保留实现、hook 源码依赖、iPhoneOS 原生库、IPA 完整性及原生库字节一致。沿用用户 **W Term Vault Code Signing** 身份与原构建脚本。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.41-42-unsigned.ipa`。没有安装或启动业务 App。
- 同步进入真实 GitHub 与签名双设备验收，尚未验收完成；后续代码开发转向 keyboard-interactive/MFA。SFTP 新功能继续暂停；未操作用户实际仓库或保险库。

## 仅本机范围管理（2026-10-08）

- GitHub 同步页增加“管理仅本机范围”，创建/接入空间后、首次同步前即可选择主机、身份和片段。搜索保留隐藏选择，预览区分直接选择与关联排除，确认后才保存；取消不写入。文件夹树继续参与同步，已删除记录的显式规则仍可查看和移除。详见 [SYNC_SCOPE.md](SYNC_SCOPE.md)。
- 沿用核心主机/身份关联闭包；已确认同步的记录及其关联依赖不允许直接撤回。待处理发布、轮换、发件箱和冲突审阅阻断保存。预览只返回安全摘要，保存事务重新核对业务数据、同步状态及拟选规则，拒绝过期窗口或临时更换选择；失败全部回滚。本轮保存不访问网络。
- 新增 4 项 SQLCipher 核心测试与 5 项界面测试；96 项普通 Rust 测试、26 项同步 UI 回归、1 项真实 Dart/Rust 保险库桥接（含新增接口失败路径）通过；Rust 格式/Clippy 与 Flutter 静态检查通过。9 项需要独立 SSH/SFTP/加密 fixture 的测试未重跑，相关协议未修改。
- macOS 自签名 Release 与 iOS 未签名 Release IPA 构建成功，核对 **0.1.40 (41)**、macOS 深度严格签名、包内最新范围管理实现、源码依赖、iPhoneOS 原生库、IPA 完整性及原生库字节一致。沿用用户 **W Term Vault Code Signing** 身份及现有构建脚本。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.40-41-unsigned.ipa`。
- 后续补仓库断开/更换，再完成真实 GitHub 与签名设备的双端验收。SFTP 新功能继续暂停；本轮没有访问用户实际仓库或保险库、安装或启动业务 App。

## 本机同步密钥轮换界面（2026-10-08）

- GitHub 同步页增加“轮换 / 恢复同步密钥”：新口令二次输入、恢复码展示一次及实际核验、单独发布、关闭重开恢复。停止操作保留候选；明确未发布时才可显式丢弃重建，未知结果仅允许恢复核对。详见 [SYNC_ROTATION.md](SYNC_ROTATION.md)。
- 新增 Flutter/Rust 调用链及本机状态读取，不提供恢复码读回。生成前核对仓库 ID、远端版本、信封及认证快照与已确认基线；核验/发布/丢弃绑定批次编号。丢弃事务保持旧活动密钥及业务记录，发布读回成功后才激活新密钥，后续编辑继续普通同步。
- 新增 2 项 HTTP/SQLCipher 服务流程测试与 5 项界面测试；92 项普通 Rust 测试、21 项同步 UI 回归及 1 项实际 Dart/Rust 保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查通过。9 项需独立 SSH/SFTP/加密 fixture 的测试本轮未重跑，相关协议未修改。
- macOS 自签名 Release 和 iOS 未签名 Release IPA 构建成功，核对 **0.1.39 (40)**、macOS 深度严格签名、包内最新 Rust 实现、源码构建依赖、iPhoneOS 原生库、IPA 完整性及原生库字节一致。沿用用户 **W Term Vault Code Signing** 身份与构建脚本。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.39-40-unsigned.ipa`。
- 后续补仅本机范围选择及仓库断开/更换，然后推进真实仓库与签名双设备验收；SFTP 新功能继续暂停。没有访问用户真实 GitHub、保险库或启动业务 App。

## 已绑定设备接入新同步密钥（2026-10-08）

- GitHub 同步页增加“接入新同步密钥”：选择新同步口令/恢复码、显式确认、输入即时清除、失败重试与取消。已有待处理批次和未保存设置时阻断。接入仅更换本机密钥，不自动上传或合并业务数据；下一次手动同步仍走三方合并/冲突审阅。
- Rust 验证仓库 ID、提交祖先、同步空间、信封与密文，解密后复核远端未变化。事务内归档旧密钥、安装新密钥、设置持久 `key_revision` 读取下限并失效旧审阅；保留原合并基线与本机业务编辑，普通同步确认后再推进检查点。拒绝恢复历史旧密钥、有待处理发布时切换，以及接入后未同步就再次轮换。
- 新增 Flutter/Rust 完整调用链和 4 项核心、4 项界面测试。90 项普通 Rust 测试、16 项同步 UI 回归、1 项真实 Dart/Rust 保险库桥接（含新接口失败路径）通过；Rust 格式/Clippy 与 Flutter 静态检查通过。9 项需独立 SSH/SFTP/加密 fixture 的测试本轮未重跑，相关协议未修改。详见 [SYNC_KEY_ADOPTION.md](SYNC_KEY_ADOPTION.md)。
- macOS 自签名 Release 和 iOS 未签名 Release IPA 构建成功，核对 **0.1.38 (39)**、完整 macOS 签名、iPhoneOS 原生库、hook 源码依赖、包内新接口/读取下限实现及 IPA 完整性/原生库字节。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.38-39-unsigned.ipa`；保留用户自签名脚本、Touch ID 实现与工具链设置，没有安装或启动业务 App、访问用户真实仓库。
- 下一步补本机发起轮换的界面，真实 GitHub/签名双设备验收仍未完成；发布结果未知且远端已换钥的批次继续保留，不提供强制覆盖。SFTP 新功能继续暂停。

## 同步竞争后的可验证恢复（2026-10-08）

- 接入现有“恢复待处理同步”按钮：从未更新远端分支，或首次 PATCH 明确被 409/422 拒绝的普通批次，在远端变更后核对仓库身份、祖先关系、密钥及密文，原子清理旧发布记录/发件箱/待处理状态，然后保留本机当前数据重新合并。后续编辑不回滚，有冲突继续保留双方进入现有审阅界面。
- 新增持久化 `ref_update_started`，必须在 PATCH 前写入；写入失败不发送。网络不明、5xx、响应丢失和旧版缺字段日志保守保留，后续拒绝不能抹去此前的不确定性。轮换批次不自动取消；不强推、不无限重试、不提供忽略未知结果的清理按钮。详见 [SYNC_RECOVERY.md](SYNC_RECOVERY.md)。
- 新增 5 项 HTTP/SQLCipher 场景，18 项 GitHub 专项、86 项普通 Rust 测试、22 项 Flutter 同步/冲突/保险库/快速解锁回归和 1 项真实 Dart/Rust 保险库桥接通过；Rust 格式/Clippy 与 Flutter 静态检查通过。本轮未改 SSH/SFTP 协议，9 项需独立 fixture 的测试未重跑。
- macOS 自签名 Release 与 iOS 未签名 Release IPA 构建成功，已核对 **0.1.37 (38)**、macOS 深度严格签名、iPhoneOS 原生库、构建依赖包含本轮源码、包内发布标记实现及 IPA ZIP/原生库字节完整性。产物：`build/macos-signed/Build/Products/Release/W Term.app`、`build/ios/wterm-ios-0.1.37-38-unsigned.ipa`。沿用用户自签名身份，未安装或启动业务 App。
- 下一步其他设备换钥接入，随后真实仓库双设备验收。SFTP 新功能继续暂停；本轮未访问用户真实 GitHub 或凭证，自动化不能代替真机验收。

## macOS 自签名 Touch ID 的 -34018 修复（2026-10-07）

- 用户实测证实 0.1.35 的签名放行未解决 Data Protection Keychain 权限拒绝。本轮 macOS 快速解锁改为 Secure Enclave P-256 + ECDH/HKDF-SHA256/AES-256-GCM 加密信封，不再通过旧 Keychain 项读写或删除。硬件私钥保留 `biometryCurrentSet`；成功恢复并解密后才保存启用记录。认证取消不先删除旧登记。
- 按用户要求取消默认 designated requirement 相等检查，保留 unsigned/ad-hoc、证书、标识和完整性检查。iOS Keychain/Face ID 逻辑未改；macOS 升级需用主密码解锁后重新启用，旧 Keychain 项不迁移、不回退读取，详细说明见 [MACOS_SIGNING.md](MACOS_SIGNING.md)。
- 10 项原生加密/文件检查通过；带 App Sandbox、无 Apple Keychain 权限的真实自签名测试 App 成功创建和恢复硬件密钥，禁止交互时解密明确返回 LAError.notInteractive (-1004)，非 -34018。此测试仅使用临时随机凭证，不访问用户保险库、不弹认证窗口。
- 10 项 Flutter 快速解锁/保险库回归和静态检查通过；签名样本回归通过。真实指纹成功/取消/变化、退出重开及跨版本读取仍待真机交互验证。
- 用户自签名脚本构建 **0.1.36 (37), arm64** 成功，产物 `build/macos-signed/Build/Products/Release/W Term.app`；完整签名、新预检、版本和原生代码包含情况已核对。未安装或启动业务 App，未构建 iOS。

## macOS 稳定自签名与 Touch ID 预检（2026-10-07）

- 保留用户已修改成功的自签名构建脚本。新增原生 `BiometricSigningPolicy`，移除 Team ID / Apple Keychain entitlement 的签名类型门槛，允许默认稳定证书身份的 Apple Development、Developer ID 和自签名版本。拒绝 unsigned、ad-hoc、错误标识、签名篡改及非默认 designated requirement；完整性检查在后台队列执行。
- 启用与读取快速解锁均执行签名预检；检查不可用时不放行。继续使用 Data Protection Keychain 和 `biometryCurrentSet`，不降低凭证保护。修正替换旧凭证时 `-34018` 未被捕获的问题，明确区分签名准入和系统钥匙串授权。
- 自签名与 Apple Development 的实际临时程序测试通过：unsigned/ad-hoc 拦截、稳定身份与更新版本放行、错误标识/弱 requirement/篡改拒绝、当前运行进程验证；跨构建 requirement 相同。10 项快速解锁/保险库回归与 Flutter 静态检查通过。本机无 Developer ID 证书，未做该类型的真实签名测试。
- 使用用户脚本成功构建 **0.1.35 (36), arm64**，身份 **W Term Vault Code Signing**，产物 `build/macos-signed/Build/Products/Release/W Term.app`，`codesign --verify --deep --strict` 通过。签名预检通过不代表系统一定准许自签名 App 访问受保护钥匙串；真实 Touch ID 启用/取消/退出重开/跨版本复用待用户真机验收。本轮未安装、启动 App 或访问用户保险库，未构建 iOS。
- 详细规则与操作见 [MACOS_SIGNING.md](MACOS_SIGNING.md)。下方个人团队构建为历史记录，当前产物已由自签名版本替换。

## macOS 个人团队签名构建（2026-10-07）

- 按用户已保存的 Xcode 个人团队配置修改 `scripts/build-macos-signed.sh`：默认读取 Runner 的团队、Release/当前 Mac 架构、Apple Development 自动签名；可用环境变量选择 Debug 或其他已有团队。Flutter 只做配置生成，再执行一次 Xcode 构建，产物位于独立 `build/macos-signed`。
- 初次 generic Mac 目标无法生成带钥匙串权限的描述文件；改为当前 Mac，并允许 Xcode 自动开发设备注册和 provisioning 后成功。新增 Debug/Release 生物识别 entitlement 文件，Release 不带 JIT；保留 bundle ID 和用户 Xcode 团队配置。
- 脚本加入签名类型、TeamIdentifier、沙盒/文件/网络/Keychain 权限校验。实际完整脚本成功，`codesign --verify --deep --strict` 通过；额外核对四个内嵌框架均为同团队 Apple Development 签名、应用标识与嵌入描述文件一致、Rust 库晚于源码。语法与 entitlement plist 校验通过；此轮只调整构建配置，未重跑业务测试。
- 签名产物：`build/macos-signed/Build/Products/Release/W Term.app`，0.1.34 (35)，arm64。个人团队开发描述文件有效至 2026-10-14 19:12:32（北京时间）。未进行 Developer ID 公证、安装、启动或真实 Touch ID 测试；签名权限通过不等同于生物识别验收。说明见 [MACOS_SIGNING.md](MACOS_SIGNING.md)。

## 本轮同步冲突选择（2026-10-07）

- GitHub 同步页新增“处理同步冲突”：本机/远端摘要、变化字段、逐项选择、明确删除标签和最终确认，没有预选值。密码/私钥/私钥口令及命令正文不返回 Flutter，文件夹仍按整棵树选择。确认前保留双方；确认后用选择版本替换未选版本，不自动复制记录。详见 [SYNC_CONFLICTS.md](SYNC_CONFLICTS.md)。
- 新增 SQLCipher 冲突审阅记录，关闭重开可继续；本机数据、操作版本或远端提交变化拒绝旧选择。身份删除涉及主机时补全依赖条目，禁止保留悬空身份引用。应用、保存待处理批次及清除审阅同事务；失败整体回滚，成功后旧编号不能重放。
- 发布复用既有发件箱；响应丢失时恢复待处理批次，不重新应用选择。用户关闭/取消窗口不会自动选择任何一方。未提交的界面选择不持久化；已解决的旧版本不独立归档，可在确认前使用加密备份。
- Rust 格式/Clippy、81 项普通 Rust 测试、9 项 SSH/SFTP 协议与独立加密互操作、146 项 Flutter 回归（含构建依赖测试）、2 项真实 Dart/Rust 桥接及 Flutter 静态检查通过。新增 4 项冲突核心测试与 5 项界面测试，扩展已有 HTTP 双库测试覆盖远端变更、刷新审阅、响应丢失和收敛；既有部分界面点击命中提示不影响断言。
- macOS Debug 与 iOS 未签名 Release IPA 构建成功，核对 0.1.34 (35)、MacOSX/iPhoneOS、包内 Rust 库晚于本轮源码、hook 包含新增 review 模块，以及 IPA 完整性和原生库字节。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.34-35-unsigned.ipa`。未安装或启动应用，未访问用户真实仓库。
- 真实 GitHub、签名双端和四周日用仍未验收；竞争后的取消/重新合并、其他设备换钥接入和仅本机范围 UI 仍待完成。继续暂停 SFTP 新功能。

## 本轮 GitHub 权限与 404 诊断（2026-10-07）

- 用户确认创建同步空间的 404 源于令牌权限未配置。旧版把所有 HTTP 失败都显示为“未确认发布，待处理状态已保留”，无法区分初始化读取和实际发布，本轮已移除此误导提示。
- 错误现在标明读取仓库、分支、提交、目录、文件或发布阶段。仓库 404 提示仓库名称、Resource owner、Repository access 和组织授权；分支 404 提示大小写、Contents 权限及空仓库首次提交；401/403/409/422/429/服务端错误分别给出检查方向。错误继续屏蔽服务端正文及令牌。
- 设置页增加“检查仓库与分支”，无需同步口令，只读取远端，不生成密钥、不合并、不提交、不清除待处理数据。未保存设置时禁用，支持取消；成功不宣称已验证令牌的 Contents 写入权限。补充分支和令牌字段说明。
- 新增 HTTP 测试覆盖不同阶段的 404/409/401/403、初始化无残留、修正权限后直接创建、已有空间检测、检查无写入及实际待处理批次保留；新增界面检查/失败/重试/未保存设置测试和真实桥接无配置错误路径。Rust 格式/Clippy、13 项 GitHub 专项、11 项同步/工作区界面测试、1 项真实保险库桥接和 Flutter 静态检查通过。本轮未重跑与改动无关的全部 SSH/SFTP 测试，上一轮完整回归记录见下文。
- macOS Debug 与 iOS 未签名 Release 构建成功，核对 0.1.33 (34)、iPhoneOS、包内 Rust 库晚于本轮源码、hook 输入及 IPA 完整性。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.33-34-unsigned.ipa`。未安装或启动应用，未访问用户真实仓库；用户修正权限后的实际同步结果待确认。

## 本轮 GitHub 手动同步入口（2026-10-07）

- 侧栏新增“GitHub 同步”：已有私有仓库/分支配置、令牌 SQLCipher 保存与替换、创建/接入空间、范围授权、恢复码实际核验及手动同步。令牌不回填，不加入快照；设置有未保存改动时禁止初始化和同步。详见 [SYNC_SETUP.md](SYNC_SETUP.md)。
- 新增 Rust `sync::service` 和完整 Flutter/Rust 接口。同步状态、密钥与仓库数字 ID 绑定原子安装；错误口令、损坏文件或保存失败不留下部分设置。新建空间核验恢复码前禁止发布；未确认且未发布时可重新生成丢失的恢复码。接入后点击同步才合并业务数据。
- 手动流程串联读取、认证解密、三方合并、持久化批次、发布与核对回执。失败重试优先完成原批次；双端冲突保留双方并停止，远端换钥停止。同步后侧栏主机/身份刷新；命令片段下次打开读取新数据。
- 网络操作临时借用 SQLCipher 连接，不在等待网络期间持有全局保险库互斥锁；取消/锁定会通知结束，过期任务不会重新挂接旧数据库。同步期间其他保险库操作返回忙碌。生成代码、接口、Flutter 设置窗口均已接入，非单独底层模块。
- Rust 格式/Clippy、76 项普通 Rust 测试、9 项 SSH/SFTP 与独立加密互操作、140 项 Flutter 测试（含构建依赖测试）及 2 项真实 Dart/Rust 桥接通过。新增测试覆盖双库合并/冲突、口令/恢复码接入、事务回滚、恢复码替换限制、连接借用和取消/锁定重开；界面覆盖令牌保密、未保存设置、范围授权、恢复码核验、失败重试、取消和小屏键盘布局。既有部分 Flutter 测试仍有非致命点击命中提示，断言通过。
- macOS Debug 与 iOS 未签名 Release IPA 构建成功，已核对 0.1.32 (33)、MacOSX/iPhoneOS、arm64、ZIP 完整性及 IPA 内 Rust 库字节。两个平台 hook 均登记新增 Rust 源文件与 Cargo.lock，包内原生库时间晚于本轮源码，避免旧库复用。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.32-33-unsigned.ipa`。没有安装/启动用户应用，没有连接真实用户 GitHub 或上传用户数据。
- 当前限制：真实 GitHub 与签名设备未验收；冲突选择、竞争后重新合并、其他设备换钥接入、仅本机范围开关与解除绑定尚未提供。REST 快进不是严格 CAS，不能声称外部管理员强推竞态已解决。下一轮优先补同步冲突/恢复，继续暂停 SFTP 新功能，Windows/Android 顺序不变。

## 本轮 GitHub HTTPS 传输核心（2026-10-06）

- 新增 `sync::github`，使用 reqwest 0.12.28/rustls 访问固定 GitHub.com API；验证私有仓库、写权限、稳定仓库 ID 和指定分支。两份加密文件通过同一个 tree/commit 发布，保留其他根目录文件，分支更新固定 `force: false`。
- 首次网络写入前保存发布记录，推进分支前必须保存候选提交号；读取分支祖先及同提交两份文件，核对父版本、blob 摘要和发件箱字节后才确认。确认同时清除发布记录、处理发件箱/检查点及密钥轮换，失败整体回滚。响应丢失可在关闭重开后仅核对原提交，包含后续子提交时也不重复发布。
- 流式限制响应容量、固定文件类型和数量；拒绝截断 tree、半套文件、符号链接、错误 blob、错误仓库 ID 和回退历史。禁重定向/隐式请求重试；错误不带服务端正文或令牌。每请求 30 秒、整次操作 120 秒，祖先遍历上限 64。
- 新增 10 项回环 HTTP 测试，覆盖发布/读取、竞争、响应丢失、权限及错误状态、篡改、日志先于发布、SQLCipher 回滚、固定仓库、回退、文件类型和轮换。Rust 格式/Clippy、73 项普通 Rust 测试、8 项 SSH/SFTP 协议测试、1 项独立加密互操作及真实转发桥接通过。最后补充首次上传的目录容量预留保护，再次通过 Clippy 和全部 10 项 GitHub 专项测试。
- Flutter 静态检查、133 项回归及真实保险库桥接通过；含转发共 2 项真实 Dart/Rust 桥接通过。既有目录历史/排序测试仍有非致命点击命中提示，断言通过。最终 macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对 0.1.31 (32)、iPhoneOS/arm64、Rust framework 与 ZIP 完整性。未启动或替换用户应用。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.31-32-unsigned.ipa`。
- 最终产物复核发现上游 Cargo dep-info 解析按空格拆开路径，`W term` 路径导致部分原生源码改动未触发增量构建。新增项目级 `hook/rust_inputs.dart` 显式登记源码文件/目录、Cargo 清单/锁文件和编译配置，保持用户 Clang 17 配置不变；新增含空格路径、新模块和排除生成目录的测试通过，静态分析通过。修复后重新构建并检查依赖清单及库文件时间，避免只凭构建命令成功交付旧库。Flutter 为此前 133 项应用回归加此轮 1 项构建钩子专项。
- 尚无账户/同步 UI、令牌持久化、空仓库初始化、竞争后的自动取消/重新合并或其他已绑定设备换钥。没有访问真实用户仓库；本地 HTTP 测试不能当作 GitHub 线上或真机验收。REST 快进保护不是严格 CAS，外部强推竞态及分支策略仍待处理。详见 [SYNC_GITHUB.md](SYNC_GITHUB.md)。下一步账户配置和手动同步闭环；继续暂停 SFTP 扩展。

## 本轮本机分阶段同步密钥轮换（2026-10-05）

- 新增 `sync::crypto::rotation`：生成独立候选密钥/信封及新恢复码，候选与轮换批次共同持久化；核验恢复码后才能由发件箱生成可发送内容。暂存时活动密钥保持不变；操作版本过期、尚未完成首次同步或已有待处理操作时均不能开始轮换。
- 发件箱内容核对成功后，同事务保存旧密钥、切换活动密钥、删除候选、确认检查点及回执。连续换钥后的历史密文可通过本机保留密钥读取，之后普通上传使用新活动密钥。最多保留 16 把旧密钥，不自动淘汰。
- 轮换只重加密已确认快照，保留后续业务编辑。未知发布结果继续保留候选与原密文；候选丢失/损坏不会退回旧密钥上传。取消、归档、活动密钥或回执保存失败时事务整体回滚。
- 沿用 SQLCipher schema 3 和密文 v1。待处理记录增加轮换标记，旧记录缺失此标记按普通批次解释；新候选/历史 metadata 受容量、空间、编号和信封认证检查。恢复码不写入候选记录。
- 新增 7 项专项测试；修正测试临时目录生命周期后，Rust 格式/Clippy、63 项普通 Rust 测试、8 项 SSH/SFTP 协议测试、1 项独立加密互操作及真实转发桥接通过。
- Flutter 静态检查、133 项回归及真实保险库桥接通过；含转发共 2 项真实 Dart/Rust 桥接通过。既有目录历史/排序测试有非致命点击命中提示，断言通过。macOS Debug 和 iOS 未签名 Release IPA 构建成功，已核对 0.1.30 (31)、iPhoneOS/arm64、Rust framework 与 ZIP 完整性。未启动或替换用户应用。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.30-31-unsigned.ipa`。
- 当前仅本机发起的核心流程，无应用入口、GitHub 或其他已绑定设备的自动换钥。旧仓库历史与旧备份不会因换钥失效，新恢复码也不能恢复另一台设备从未保存的历史密钥。真实远端发布、跨设备换钥、进程终止/断电、真机资源和独立安全审查仍待验收。详见 [SYNC_ROTATION.md](SYNC_ROTATION.md)。下一步 GitHub 传输；继续暂停 SFTP 扩展。

## 本轮同步密文发件箱（2026-10-05）

- 新增 `sync::outbox`：将首次生成的密文包和密钥信封保存到 SQLCipher 后才返回，重试及关闭/重开复用原字节；每次读取重新核对操作版本、仅本机依赖、密钥信封、认证快照和待处理候选。
- 远端读回内容必须与原密文/信封逐字节一致，批次及父版本匹配，才能原子推进检查点、清理发件箱和保存内容摘要回执。重复确认幂等，旧回执不确认下一批，之后的本机编辑不被覆盖。存在发件箱时普通确认入口拒绝，避免绕过内容核对。
- 首次保存失败不返回待发送字节；确认或取消失败整体回滚，保留原批次。未知网络结果不能自动取消；只有已确认未发布才可取消并重新合并。若本机隐私依赖变化，阻止继续发送；已被远端接受的在途批次仍允许记录真实发布结果。
- 新增 8 项测试，覆盖稳定字节、持久回执、后续编辑、错误内容/父版本、有效但不同快照替换、损坏/过期/超大记录、保存/确认/取消回滚、隐私依赖变化、仅拉取和过旧确认。Rust 格式/Clippy、56 项普通 Rust 测试、8 项 SSH/SFTP 协议测试、1 项独立加密互操作及真实转发桥接通过。
- Flutter 静态检查、133 项回归及真实保险库桥接通过；与上述转发桥接共 2 项真实 Dart/Rust 桥接测试。既有目录历史/排序测试仍有非致命点击命中提示，断言通过。macOS Debug 和 iOS 未签名 Release IPA 构建成功，已核对 0.1.29 (30)、iPhoneOS/arm64、Rust framework 和 ZIP 完整性。未运行或替换用户应用。产物：`build/macos/Build/Products/Debug/W Term.app`、`build/ios/wterm-ios-0.1.29-30-unsigned.ipa`。
- schema 3 不变；无新增应用入口、真实 GitHub 传输或用户数据迁移。提交来源/分支/祖先核对、远端并发写入、密钥轮换、真实进程终止/断电和真机验收仍待完成。详见 [SYNC_OUTBOX.md](SYNC_OUTBOX.md)。继续暂停 SFTP 扩展。

## 本轮同步加密与恢复核心（2026-10-05）

- 新增 Rust `sync::crypto`：独立随机同步密钥、Argon2id 同步口令派生、AES-256-GCM/HKDF 快照封装、带校验的随机恢复码，以及两条解锁路径共同校验的密钥信封。空间、密钥编号、批次和父提交参与认证；固定 KDF 参数及有界解码避免外部参数无限放大资源使用。
- 同步密钥在 SQLCipher `metadata.sync_key_v1` 内托管，恢复码/同步口令不存入该记录；拒绝覆盖现有密钥或跨越待处理批次安装。加密待处理候选前重新检查仅本机依赖。沿用 schema 3，不自动开启用户同步，不新增 Flutter 明文凭证读取接口。
- 新增 8 项普通加密测试和 1 项独立 Python `cryptography` 双向互操作测试，覆盖口令/恢复码、密文和头部篡改、另一解锁槽损坏、容量、随机化、关闭重开及另一保险库恢复、仅本机排除。仅用合成数据，无真实用户凭证。
- Rust 格式、Clippy、48 项普通 Rust 测试、8 项既有 SSH/SFTP 协议测试和 1 项独立加密互操作测试通过；Flutter 静态检查、133 项回归及 2 项真实 Dart/Rust 桥接测试通过。既有目录历史/排序点击命中提示未影响断言。
- macOS Debug 与 iOS 未签名 Release IPA 构建成功；已核对 0.1.28 (29)、iPhoneOS/arm64、Rust framework 与 IPA 完整性。产物：`build/macos/Build/Products/Debug/W Term.app` 和 `build/ios/wterm-ios-0.1.28-29-unsigned.ipa`。未替换或启动用户应用，未签名部署。
- 本轮是底层原型：无同步/恢复界面、GitHub 传输、密钥轮换或密文发件箱。有效历史密文仍可通过认证，远端版本核对和防回滚待实现；未完成真机 KDF 性能、多设备验收或独立安全审查。格式及后续边界见 [SYNC_CRYPTO.md](SYNC_CRYPTO.md)。继续暂停 SFTP 新功能。

## 本轮持久化同步状态与仅本机规则（2026-10-04）

- 新增 Rust `sync::state`，将设备 ID、同步空间、操作版本、远端/本机检查点、待处理批次和回执保存到 SQLCipher `metadata`。保险库 schema 3 不变。当前仍为 Rust 底层实现，应用没有同步入口，也不会自动初始化用户数据。
- 准备批次将业务合并、已读取的远端基线及待处理候选原子提交；候选只有通过匹配的远端回执才成为新基线。重开保险库恢复同一批次；重复确认幂等且不覆盖准备后的本机编辑。仅拉取可以确认已有远端版本。
- 主机、身份及片段支持仅本机策略，主机与凭证双向关联排除。远端同 ID 的现存数据冲突时拒绝，删除标记不能删除本机专用记录；已发布的现存记录暂不允许直接切换为仅本机。文件夹树不提供独立排除；UI 开关、范围预览和远端撤回流程仍待接入。
- 已确认远端未接受批次时，可取消后重新合并，保留收到的数据和用户编辑；重试基于已接收的远端版本，避免伪冲突。错回执、过期操作、远端数据丢失、同版本不同内容或缺失状态字段均拒绝，保留原数据。
- 新增 16 项测试，覆盖持久化恢复、私有凭证/关联主机隔离、回执、后续编辑、检查点失败整体回滚、远端冲突/删除、依赖变更、仅拉取、恢复参与同步、提交竞争及损坏状态保护。加上既有 13 项，同步专项共 29 项。
- 本轮静态检查、Rust 格式/Clippy、40 项普通 Rust 测试、8 项 SSH/SFTP 协议测试、133 项 Flutter 回归及 2 项真实桥接测试通过。最终缺字段保护后重新执行全部普通 Rust 测试；既有历史/排序测试有非致命点击命中提示。
- 最终 macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对 0.1.27 (28) 版本、iPhoneOS/arm64、Rust framework 与 IPA 完整性。网络认证加密、恢复码、GitHub 传输、账户授权及真实进程中断/真机验收均未完成；本轮模拟回执不能当作真实 GitHub 发布验证。

## 本轮同步协议与合并核心（2026-10-04）

- 新增 `rust/src/sync`，实现版本化快照、稳定记录 ID、设备计数版本、显式删除标记、三方合并及 SQLCipher 适配器。沿用保险库 schema 3；捕获使用单个读取事务，应用合并使用 IMMEDIATE 事务及本机快照复核。
- 单端变化自动接受；两端不同修改、修改/删除、密码冲突保留双方完整内容并阻止整个计划写入。合并后身份引用失效、旧计划、无效密钥、协议/空间/版本/容量不符均拒绝；写入失败整体回滚。
- 文件夹暂作为整棵树的固定记录处理，双端修改会整体冲突。当前没有冲突选择界面、同步检查点持久化、“仅本机保存”规则、网络加密封装、恢复码或 GitHub 传输；应用没有新增同步按钮，不改变用户保险库。详见 [SYNC.md](SYNC.md)。
- 新增 13 项 Rust 同步测试：两个独立加密库首次导入与收敛、独立/相同编辑、密码及编辑/删除冲突、删除标记、身份引用保护、旧计划拒绝、无效密钥回滚、加密软件私钥解析，以及协议与合并后容量边界。测试使用生成的密钥及合成密码。
- 本轮静态检查、Rust 格式/Clippy、24 项普通 Rust 测试、8 项 SSH 协议测试、133 项 Flutter 回归及 2 项真实 Dart/Rust 桥接测试通过。最终一致性读取修改另执行全部 13 项同步专项测试；既有历史/排序界面测试仍有非致命点击命中提示。
- macOS Debug 与 iOS 未签名 Release IPA 已按最终代码构建成功，核对 0.1.26 (27) 版本、iPhoneOS/arm64、Rust framework 与 ZIP 完整性。本轮底层测试不代表跨设备同步已可用或真机验收完成。

## 本轮路线调整与本地 SSH 转发（2026-10-04）

- 执行路线以 [ROADMAP.md](ROADMAP.md) 为准：完成本地转发后优先实现 GitHub 加密同步，再补齐 SSH 连接能力、Apple 稳定化和 Windows。暂停 SFTP 新功能，保留缺陷修复。
- 会话顶部新增“端口转发”。可指定目标主机/端口和本地端口，`0` 自动分配；只监听 `127.0.0.1`，可刷新查看目标连接错误、单独停止。窗口关闭继续运行，停止、远端终端退出和会话断开均释放资源；iOS 切后台仍按现有策略断开。
- 每会话最多 8 条，每条最多 32 个并发连接；目标 SSH 通道建立超时 15 秒。规则暂不保存、不自动恢复；远程转发与动态 SOCKS 尚未实现。
- 启动/停止成功后立即反映结果，即使后续列表刷新失败也保留已确认状态。macOS Release 沙盒补充网络监听权限。
- 新增真实 Dart/Rust 隧道测试，覆盖 65,537 字节双向传输、TCP 半关闭、列表/停止、端口重新绑定、远端终端退出自动释放，以及已结束会话拒绝创建。协议测试还覆盖端口占用、服务端拒绝、活动连接关闭和显式断开释放。
- Flutter 静态检查和 133 项测试通过；Rust 11 项普通测试、8 项协议测试通过；真实转发桥接 1 项通过；保险库桥接 1 项沿用 2026-10-03 本轮代码验证结果。既有目录历史和文件排序测试出现非致命点击命中提示，断言通过。
- 上次被中断的目录上传隐藏项过滤改动已完成回归并保留，此后不继续扩展 SFTP。
- macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对 0.1.25 (26) 版本、IPA 完整性、iPhoneOS/arm64、Rust framework 及 macOS Debug 监听权限；真实 OpenSSH、签名 macOS 沙盒、iOS 真机/后台和长连接压力验证仍待完成。

## 本轮 SFTP 目录导航历史（2026-10-03）

- 文件面板提供后退、前进和目录历史菜单，使用服务器返回的规范路径；只有目录读取成功才提交历史位置，失败保留原目录并恢复路径栏。
- 刷新当前目录不重复记录、不丢失前进历史；后退后进入新目录截断旧前进分支。每个面板最多 100 条，关闭会话清除，不同步或持久化，不保存滚动位置。
- 加载/传输时禁用导航。126 项 Flutter 全量测试与静态检查通过，新增历史分支、边界、成功提交及 320px 导航测试。既有排序菜单测试仍有非致命命中提示，断言通过。Rust 协议未修改；实际目录删除/权限变化后的导航与真机操作仍待人工验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对 0.1.24 (25) 版本、IPA 平台、Rust framework 与 ZIP 完整性。

## 本轮上传任务搜索与筛选（2026-10-03）

- 上传任务窗口增加文件名/相对路径搜索、六种状态筛选、匹配数量与全批状态汇总；随任务状态实时更新，支持清除搜索和空结果提示。
- 过滤不修改任务集合、顺序及操作范围；重试按钮明确为“重试全部失败项”，取消仍作用于全批剩余任务。手机键盘出现时窗口内容可滚动。
- 122 项 Flutter 全量测试与静态检查通过，新增组合过滤、实时状态变化和手机键盘下重试范围测试。既有排序菜单测试仍有非致命命中提示，断言通过。Rust 与平台授权未修改；真实大批量上传和原生键盘交互仍待人工验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对 0.1.23 (24) 版本、IPA 平台、Rust framework 与 ZIP 完整性。

## 本轮跳过同名文件（2026-10-03）

- 同名文件冲突新增“跳过”，继续后续任务，保持服务器已有内容；支持本批后续冲突复用，不跨失败重试或新批次记忆。
- 任务模型新增 skipped，列表与汇总单独显示；跳过不计为成功/失败，不进入重试失败项。目录创建冲突仍拒绝，不合并已有目录。
- 119 项 Flutter 全量测试及静态检查通过，新增跳过选择、策略复用和失败重试隔离测试。已有排序菜单测试仍有非致命命中提示，断言通过。Rust 核心未修改；真实服务器批量冲突/跳过和真机交互仍待人工验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功并核对 0.1.22 (23) 版本、IPA 平台、Rust framework 与 ZIP 完整性。

## 本轮批量上传冲突选择（2026-10-02）

- 同名文件弹窗增加默认关闭的“对本批后续冲突使用相同选择”。仅在明确选择替换/保留两个后记忆，未勾选时逐个询问，取消仍停止剩余任务。
- 选择对象每次 uploadFiles 调用独立创建，不跨会话、批次或失败重试继承覆盖授权。每项仍先 reject，发生冲突才使用已选策略；策略执行失败直接记为失败，避免循环重试。
- 目录上传冲突显示相对路径，目录创建拒绝与核心原子替换限制保持不变。
- 116 项 Flutter 全量测试及静态检查通过，新增策略作用域、重试隔离与手机选择测试。既有排序菜单测试仍有非致命命中提示，断言通过。Rust 核心未修改；真实服务器连续重名上传、替换拒绝及真机交互待人工验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功并核对 0.1.21 (22) 版本、IPA 平台、Rust framework 与 ZIP 完整性。

## 本轮上传目标目录名称（2026-10-02）

- macOS/iOS 文件夹上传预览可编辑目标根目录名称，实时显示新的相对路径；只调整远程路径，不改本地名称、子目录结构、父任务索引或文件大小统计。
- 拒绝空名称、点目录、路径分隔符和控制字符；上传核心仍拒绝已有目标根目录。失败重试使用已确认的目标名称。
- 预览支持整窗内容滚动，手机键盘显示时仍可确认/取消。113 项 Flutter 全量测试及静态检查通过，新增目录映射、非法名称与手机键盘验证。Rust 和原生授权代码未修改；原生键盘与服务器上传仍待实机验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功并核对 0.1.20 (21) 版本、IPA 平台、Rust framework 与 ZIP 完整性。

## 本轮 macOS 文件夹拖放（2026-10-02）

- Finder 单个目录拖入当前活动文件面板后，复用扫描、可取消进度、明细预览与确认，随后进入现有任务列表。多文件仍可一起拖入；混合文件/目录或多个目录整体拒绝，避免部分上传。
- 扩展 FolderAccess 以持有 desktop_drop 的 Apple bookmark 授权；扫描前申请，供本批次和重试复用，取消/替换/关闭时释放，正在传输时延迟释放。无 bookmark 的容器项目不请求额外授权，实际访问失败仍报告错误。
- 110 项 Flutter 全量测试与静态检查通过，新增 4 项拖放分类、授权拒绝、在途保留和无 bookmark 路径测试。既有排序测试有非致命命中提示，断言通过。测试使用平台通道模拟；真实 Finder 授权、云盘目录和跨会话拖放隔离仍待人工验收。
- iOS 继续使用原生目录选择器；Rust 协议和目录上传规则未变。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功，已核对版本 0.1.19 (20)、IPA 平台、Rust framework 和 ZIP 完整性。

## 本轮目录上传明细预览（2026-10-02）

- macOS/iOS 共用上传预览窗口，显示文件数、目录数（含根目录）、扫描总大小及滚动的相对路径列表；各文件显示扫描大小。
- 扫描仅读取文件长度元数据，不读取内容；总大小不承诺文件系统快照一致性。支持 B/KiB/MiB/GiB/TiB 显示，保留明确确认及取消。
- 106 项 Flutter 全量测试与静态检查通过，新增 3 项大小标签和手机确认/取消测试，并扩展真实临时文件的统计断言。原有排序测试仍有非致命命中提示，断言通过。Rust 与原生授权代码未修改，实际云盘授权、原生预览与整批上传仍待真机验收。

- macOS Debug 与 iOS 未签名 Release IPA 均已构建并核对版本 0.1.18 (19)，IPA 平台、Rust framework 和 ZIP 完整性已验证。

## 本轮目录扫描取消（2026-10-02）

- 目录扫描显示已扫描项目数，提供取消按钮；遍历前后、目录枚举及生成最终计划前检查取消信号，关闭面板也停止后续遍历。
- 取消不返回部分计划，不触发远程目录创建或文件上传，并释放新获取的 iOS 目录授权。取消要等待正在进行的系统文件读取返回，不能强制终止云提供方的阻塞调用。
- 103 项 Flutter 全量测试及静态检查通过，新增扫描前取消、进度回调中取消与重新扫描测试。已有排序菜单测试仍有非致命命中提示，断言通过。编译结果见下表。原生目录授权和跨云盘端到端流程仍待真机验收。
- 补核对上轮 0.1.16 (17) iOS IPA 的版本和 ZIP 完整性，上轮 Swift 原生目录选择器已编译成功。

- macOS Debug 与 iOS 未签名 Release IPA 均已构建，版本 0.1.17 (18)，IPA 平台、Rust framework 和 ZIP 完整性已验证。

## 本轮 iOS 目录授权与上传（2026-10-01）

- iPhone/iPad 上传菜单提供“上传文件夹”，通过原生 UIDocumentPicker 的 folder/open 模式获取目录，复用现有扫描、确认、任务列表和失败重试。
- 原生以随机令牌保存当前会话 security-scoped URL；Dart 引用计数覆盖当前批次和正在执行的传输。取消选择/确认、扫描失败、新批次替换和关闭面板时释放；正在执行的传输结束前不提前关闭授权。
- 授权不持久化、不进入备份或同步；未新增后台上传。云文件尚未下载、提供方离线或权限失效时显示读取错误。原有 2,000 项/32 层、链接拒绝和不合并已有根目录规则保持一致。
- 101 项 Flutter 全量测试与静态检查通过；新增 5 项平台通道模拟测试覆盖取消、拒绝、只释放一次、重试复用及在途保留。测试不等同于原生授权实测；“文件”/iCloud/第三方提供方、旋转、选择器取消及整批上传仍待签名真机验收。Rust 协议核心未修改。

## 本轮 macOS 文件夹上传预览（2026-10-01）

- macOS 上传菜单支持选择目录；完整扫描后确认再上传，保留根目录、子目录、空目录、中文和隐藏文件，最多 2,000 项、32 层。拒绝链接和特殊文件。
- 根目录及子目录均使用服务器创建目录操作，不合并同名已有目录；父目录未成功创建时子项不上传。目录与文件进入同一任务列表，支持取消剩余项、重试失败项和原目标目录复用。
- 每项上传前重新检查本地项目及其父目录类型。扫描不是文件系统快照，不保证并发修改一致性；不复制权限/时间戳。取消或失败保留已创建的服务器内容。
- 本轮只接入 macOS 按钮选择，未支持拖入目录；iOS 当前 file_selector 仅提供文件导入，目录授权需要后续原生适配，暂不展示此入口。共享扫描及任务逻辑可复用，但尚未达成最终平台一致性。
- 静态检查、96 项 Flutter 全量测试通过（新增 5 项真实临时目录测试：层级/中文/空目录/隐藏文件、文件与目录链接、扫描上限、无效来源）。原有排序菜单测试仍有非致命命中提示，断言通过。Rust 与协议未修改；macOS 沙盒目录授权、服务器重名阻断和中断后重试的整批端到端验收待人工完成。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功并核对版本 0.1.15 (16)；已验证 IPA 平台、Rust framework 和 ZIP 完整性。

## 本轮下载结果与重试（2026-10-01）

- 文件面板“传输任务”菜单统一进入上传列表与最近下载记录。下载显示原路径、接收字节、保存/分享阶段与最终结果；可重新下载服务器当前内容并重新选择保存或分享。
- 修复取消桌面保存仍提示完成的问题。iOS 分别显示分享完成、取消或结果未确认，不将分享完成当成本地已保存。
- 下载和保存失败均执行临时目录清理，清理异常独立保留且不会遮盖原错误或让界面停留在忙碌状态。正在下载时禁止重复执行。
- 仅保存当前会话最近一次下载状态，不提供下载队列、字节进度、中途取消、断点续传或跨重启恢复。
- 91 项 Flutter 全量测试及静态检查通过，新增 8 项下载状态/失败/重试/清理/手机界面测试。全量测试中已有排序菜单测试产生一次非致命命中提示，断言通过。Rust 和协议未修改，沿用此前结果；真实文件选择、分享回调、清理失败及网络故障端到端流程待真机验收。

- macOS Debug 与 iOS 未签名 Release IPA 均构建成功并核对版本 0.1.14 (15)；已验证 IPA 的 iPhoneOS 平台、Rust framework 和 ZIP 完整性。

## 本轮失败上传重试（2026-10-01）

- 上传任务列表在批次完成后提供“重试失败项”，只重新排队失败记录；成功及主动取消的记录不变，同名条目按索引分别处理。
- 重试固定使用原始目标目录，重新读取原文件、重新申请 macOS 拖入文件权限，并重新确认服务器同名冲突；不复用上次替换授权，不自动重试。
- 仅保留原始文件引用，不额外持久化文件内容；文件变化时上传新内容，文件删除或权限失效时仍显示失败。新批次替换旧记录，关闭会话后不能恢复。
- 批次结束状态在目录刷新完成后发布，避免刷新期间提前重试。83 项 Flutter 全量测试与静态检查通过；Rust 和传输协议未修改，沿用此前结果。真实设备文件授权失效、网络故障后重试和同名冲突端到端验证仍待人工验收。

- macOS Debug 与 iOS 未签名 Release IPA 均已构建并核对 0.1.13 (14) 版本；IPA 的 iPhoneOS 平台、Rust framework 与 ZIP 完整性验证通过。

## 本轮批量上传任务管理（2026-10-01）

- SFTP 文件面板新增“上传任务”，实时列出本批次的等待、上传中、完成、失败和取消状态；成功记录实际路径及字节总量，失败显示错误原因。
- 支持取消剩余任务，不中断正在执行的原子上传；同名冲突选择取消时，当前项和后续项均标记取消。失败项保留结果并继续后续文件。
- 文件面板跨宽窄布局切换使用同一 GlobalKey，保留列表及进行中的批次；关闭会话停止后续排队文件。当前原生传输仍由连接生命周期管理。
- 任务仅存于会话内存，下一批替换；尚无字节进度、自动重试、下载队列、递归上传、断点续传或重启恢复。
- 80 项 Flutter 全量测试通过，覆盖任务取消边界、失败继续、同名任务独立结果和手机实时列表；静态检查通过。Rust 和协议实现未变，沿用此前验证。新增上传界面、真实传输中取消及窗口缩放仍待人工端到端验收。

- macOS Debug 与 iOS 未签名 Release IPA 构建成功，版本均为 0.1.12 (13)；已核对 IPA 平台、Rust framework 与 ZIP 完整性。布局状态调整后另重跑 9 项布局/任务测试通过。

## 本轮离线命令片段管理（2026-10-01）

- 桌面左侧与手机主机抽屉增加“命令片段”，无需 SSH 会话即可管理；管理模式点击条目编辑，终端入口仍预览确认后插入。
- 菜单增加复制命令，列表支持刷新。保存期间禁用字段、按钮和返回；失败保留名称及命令，显示错误后可以重试。
- Flutter 73 项全量测试通过，另补充桌面/手机离线入口 2 项并重跑布局测试（4 项通过），合计 75 项测试覆盖；静态分析通过。Rust/桥接沿用 0.1.10，SSH/SFTP 协议沿用 0.1.9，本轮未修改原生核心或保险库格式。
- macOS Debug 和 iOS 未签名 Release IPA 均构建成功，已核对 0.1.11 (12) 版本；IPA 已验证 iPhoneOS 平台、Rust framework 和 ZIP 完整性。新增交互仍待真机验收。

## 本轮命令片段（2026-09-29）

- 终端工具栏增加命令片段入口，支持新增、编辑、删除、名称/命令搜索及预览确认后插入。插入追加到当前终端输入，不附加回车；当前版本仅支持单行命令，不含控制字符，最多 16 KiB，每个保险库最多 1000 条。
- 片段由 Rust 在 SQLCipher 内保存，跨会话复用、加密备份和恢复。保存/删除在核心锁内读取当前集合后更新，避免不同会话覆盖整个列表；编辑已删除片段会失败。
- 保险库与备份 `user_version` 升至 3；已认证的 schema 1/2 自动升级，旧应用拒绝打开 schema 3，新应用仍可恢复旧备份。恢复片段分配新 ID 并标注“恢复”，保留双方。
- 70 项 Flutter 测试、10 项 Rust 普通/保险库测试、静态分析和 Clippy 通过。7 项 SSH/SFTP 协议测试沿用 0.1.9；本轮连接核心未改变。真实桥接测试通过（片段增删改、保险库持久化及系统 OpenSSH 私钥验证）；macOS 0.1.10 (11) Debug 已构建并核对版本，iOS 0.1.10 (11) 真机 Release 未签名 IPA 构建成功，已核对版本、iPhoneOS 平台、Rust framework 和 ZIP 完整性。
- 用户已修复并编译 iOS 0.1.9；本轮保留其 `.cargo/config.toml` 的 Clang 17 修复，不改动构建路径。

## 本轮 SFTP 远程文本编辑（2026-09-28）

- 普通文件菜单增加“编辑文本”，支持最多 256 KiB 的 UTF-8；拒绝空字符、无效 UTF-8、链接和文件夹。提供 Cmd/Ctrl+S、复制编辑内容和未保存关闭确认；保存失败保留缓冲。
- 纯 CRLF 文件在编辑时显示为普通换行，保存时还原 CRLF；UTF-8 字节大小在界面和核心双重校验。
- 保存前比较原文、权限、属主、用户组和修改时间，写完远程临时文件后再次检查，再通过服务器 POSIX rename 扩展原子替换。不支持或拒绝替换时保留原文件，尝试清理临时文件。
- 临时文件写入前设为 0600，完成后恢复并验证原有权限及 uid/gid，无法保留则拒绝提交。扩展属性/ACL 与硬链接关系不保留；读取检查与最终替换不是服务器事务，仍存在极短的并发修改窗口。仅适合普通配置文本的轻量编辑。
- Rust Clippy、9 项普通测试和 7 项 SSH/SFTP 协议测试通过，覆盖中文与 CRLF、原文冲突、超限拒绝、权限/属主保留、服务器拒绝替换和临时文件清理。67 项 Flutter 测试与静态检查通过；macOS 0.1.9 (10) Debug 构建成功，已核对 bundle 版本。
- 当轮复查确认 iOS 平台组件已恢复，随后发现旧 Clang 路径问题；用户于下一轮确认已修复并编译 iOS 新版。原生编辑器交互和真实多用户并发场景尚待人工验证。

## 本轮 OpenSSH 配置导入（2026-09-26）

- 主机栏增加导入入口：选择配置文件或粘贴内容，填写可选默认用户名，预览并勾选后保存到“OpenSSH 导入”分类。
- 支持具体 Host 别名、HostName、User、Port，应用 Host 的 `*`/`?` 和 `!` 排除规则，按首次匹配取值；支持等号、双引号及行末注释。通配规则本身不生成主机。
- IdentityFile 只作提示，不读取或关联私钥；不支持的选项阻止对应主机导入。Include、Match、反斜杠转义或续行暂不支持，整份文件报错，绝不执行命令或加载引用文件。
- 最多 64 KiB、2000 行、500 个具体主机；用户名、地址和端口验证后才可选。精确相同的名称/地址/端口/用户名跳过，已有身份、收藏和分类保持不变；同名但不同连接配置新增。
- 本轮 63 项 Flutter 测试（含系统 OpenSSH 对照）及静态分析通过；macOS 0.1.8 (9) Debug 构建成功并核对 bundle 版本。Rust 核心未改变，沿用 0.1.7 的 9 项普通测试和 6 项协议测试。iOS 平台组件阻塞未解除，未生成新版 IPA。
- 解析规则参考 [OpenSSH ssh_config 手册](https://man.openbsd.org/ssh_config)，测试包含系统 `ssh -G` 对照；原生文件选择与 iOS 真机交互尚待验收。

## 本轮 SFTP 权限管理（2026-09-26）

- 普通文件和文件夹菜单增加“权限”，实时读取服务器权限，支持三位八进制输入及所有者/用户组/其他人的读、写、执行勾选。
- 仅修改普通权限位 000–777，保留读取到的特殊权限位；不递归修改子项目，不支持符号链接或特殊文件。
- 保存前再次读取并比较原权限，发现变更时拒绝提交；保存后读取并验证结果。上述检查不是服务端事务，不能排除其他程序在检查与写入间修改路径或权限的竞争。
- Rust Clippy、9 项普通测试及 6 项真实 SSH/SFTP 协议测试通过，新增覆盖权限写后读取、冲突拒绝、非法权限拒绝和链接拒绝。56 项 Flutter 测试和静态分析通过；macOS 0.1.7 (8) Debug 构建成功并核对 bundle 版本。
- iOS 仍沿用已确认的缺少 iOS 26.2 平台组件阻塞，本轮未生成新版 IPA；原生权限窗口完整交互待人工验收。

## 本轮 SFTP 查找与排序（2026-09-26）

- 文件面板增加当前目录名称搜索（不区分大小写）、隐藏点文件开关、名称/大小/修改时间排序，以及升降序切换。默认保留显示隐藏文件，与旧版一致。
- 文件夹始终在前，缺少修改时间的项目排在同类末尾；显示设备本地时区的修改时间。无匹配项目时提示调整筛选，不误报目录为空。
- 筛选状态随当前会话保留，刷新和切换目录继续应用；不会递归搜索服务器或修改远程文件。
- 53 项 Flutter 测试、9 项 Rust 普通测试、6 项 SSH/SFTP 协议测试、静态分析和 Clippy 均通过。macOS 0.1.6 (7) Debug 构建成功，已核对 bundle 版本；完整原生界面交互仍待人工验证。iOS 仍沿用已确认的缺少 iOS 26.2 平台组件阻塞；本轮未生成 IPA。

## 本轮 SFTP 项目管理（2026-09-26）

- 文件列表右侧增加操作菜单：文件下载、文件/文件夹重命名和删除。删除前明确确认，操作结束刷新当前目录。
- 重命名保留所在目录，支持中文名称；检查同名目标（含链接），使用 SFTP 不覆盖重命名。拒绝根目录、路径穿越和无效名称。
- 删除使用 lstat 判断项目类型；链接只删除链接本身，文件夹仅允许删除空目录，不进行递归删除。
- 本轮 49 项 Flutter 测试、9 项 Rust 普通测试及 6 项真实 SSH/SFTP 协议测试通过。新增协议测试验证同名冲突、中文重命名、非空目录保护、链接目标保留、文件及空目录删除；静态分析通过。
- macOS 0.1.5 (6) Debug 构建成功，已核对 bundle 版本。iOS 仍沿用上轮已确认的缺少 iOS 26.2 平台组件阻塞；本轮未生成 IPA。真实设备文件操作交互尚待人工验收。

## 本轮独立加密私钥导出（2026-09-26）

- 私钥身份菜单新增“导出加密私钥”，使用独立口令（至少 12 个字符），不更改保存的身份或原登录口令。
- Rust 解密已保存私钥后，用 OpenSSH 格式重新加密。临时文件只包含密文，原生写入不覆盖既有目标，完成或取消平台保存后清理临时目录。私钥明文不进入 Dart 界面或剪贴板。
- macOS 使用系统保存面板，iOS 使用系统分享面板；导出期间防止重复提交，取消和失败均可重试。
- 46 项 Flutter 测试、9 项 Rust 普通/保险库测试、Clippy 和静态分析通过。真实桥接导出的文件由系统 `/usr/bin/ssh-keygen` 成功读取并验证公钥一致；另有核心测试覆盖错误口令、已有文件保护、重新导入、更换导出口令与锁定拒绝。
- macOS 0.1.4 (5) Debug 已构建成功并核对 bundle 版本；本轮复查 iOS 仍缺少 iOS 26.2 平台组件，未生成新版 IPA。系统保存/分享面板的完整人工交互尚未验收。

## 本轮软件密钥生成（2026-09-26）

- 左侧“身份与密钥”增加“生成 SSH 密钥”，填写身份名称和用户名后生成 Ed25519 身份。
- Rust 使用密码学随机源生成私钥，直接写入 SQLCipher 保险库；生成接口仅返回身份 ID，私钥不经过 Flutter 界面和剪贴板。
- 密钥身份菜单增加“查看 / 复制公钥”，兼容已导入的口令保护私钥。公钥窗口给出服务器 authorized_keys 配置说明；选择身份连接复用已有认证流程。
- 8 项 Rust 测试与 Clippy、43 项 Flutter 测试、1 项真实 Dart/Rust 桥接测试通过。覆盖不同密钥生成、持久化后重开、锁定访问拒绝、表单校验、取消、失败重试和公钥复制。
- macOS 0.1.3 (4) Debug 已编译成功并核对 bundle 版本；本轮复查 iOS 目标仍提示缺少 iOS 26.2 平台组件，未生成新版 IPA。新增功能的原生设备交互仍待人工验收。
- 本轮只提供 Ed25519 生成；独立私钥加密导出、其他算法、硬件密钥和证书仍待后续实现。生成身份可随现有加密保险库备份保存。

## 本轮文件夹管理与安装包更新（2026-09-22）

- 主机列表已恢复鼠标悬停和单击选中高亮；单击不连接，双击连接，主机菜单独立。
- 新增文件夹重命名：右侧菜单 → 重命名。数据库事务内同时更新整个子树和主机归属；保留主机 ID、身份引用、收藏与折叠状态。同名分类（含隐式父分类）拒绝合并。
- 已确认用户看到的 iOS“上传文件（不会覆盖同名文件）”属于旧版界面；本地旧 IPA 均为 `0.1.0 (1)`。上一轮 `0.1.1 (2)` 真机 IPA 已生成，本轮继续使用独立版本名 `0.1.2 (3)`。
- 解锁页和侧栏显示从实际安装 bundle 读取的版本号，用于区分源码更新与安装包更新。
- 提供 `scripts/package-ios-unsigned.sh`，生成带版本号的 iPhoneOS Release IPA；未签名，需要用户签名后安装。旧 IPA 保留。
- 本轮 Rust Clippy 与 7 项普通/保险库测试通过，包含重命名冲突、中文路径和 ID 保留；5 项 SSH/SFTP 协议测试本轮未重跑。Flutter 静态检查、40 项 Flutter 测试和 1 项真实桥接测试已通过；macOS Debug `0.1.2 (3)` 构建成功。iOS 新版构建受环境阻塞：Xcode 26.3 报告缺少 iOS 26.2 平台；尝试下载返回 Download failed，执行首次启动组件修复成功后仍缺少该平台。新版 IPA 尚未生成，现有 `0.1.1 (2)` IPA 为上一轮产物。

## 本轮上传与 Touch ID 修正（2026-09-18）

- 上传同名文件提供替换、保留两个文件、取消。保留副本在服务器端选取序号并使用不覆盖的重命名提交；取消会停止本批剩余上传。
- 替换先传到独立临时文件，再使用 `posix-rename@openssh.com` 原子提交；服务器不支持或拒绝时，不删除原文件。仅允许替换普通文件，保留普通权限位。
- macOS 可向当前文件面板拖入单个或多个文件，上传目标固定为开始时的当前目录；申请并释放沙盒文件书签授权。隐藏会话、隐藏文件面板和弹窗后的面板不接收拖放。
- 文件夹递归上传仍未实现，拖入文件夹会明确提示。
- Touch ID 增加签名权限预检与具体错误提示。当前机器没有有效签名身份，临时签名不具备所需权限；提供独立签名 entitlements 与构建脚本，不降级凭证保护。配置见 [MACOS_SIGNING.md](MACOS_SIGNING.md)。
- Rust 格式、Clippy、11 项核心/协议测试通过，包含替换成功、拒绝替换后原内容保留、连续同名副本、目录保护与临时文件清理。Flutter 静态检查、38 项 Flutter 测试、1 项真实桥接测试均通过；macOS Debug 与 iOS 模拟器 Debug 已构建成功。Finder 实际拖放和有效签名后的 Touch ID 仍待人工验收。

## 上一轮终端与解锁更新（2026-09-17）

上一轮完成 `flutter analyze --no-pub`、35 项 Flutter 测试、1 项真实 Dart/Rust 保险库桥接测试，以及 macOS Debug、iOS 模拟器 Debug 构建。Rust 核心未修改，底层协议测试沿用上一轮结果。生物识别测试使用模拟通道，不能代替实际设备的系统认证与 Keychain 验收。

- iOS inactive/hidden/paused 仅启用隐私遮罩，保留已打开的保险库；返回不重复认证。手动锁定、进程退出或系统终止后仍需解锁。SSH 后台断开策略保持独立，不承诺后台保活。
- 解锁页可勾选启用 Touch ID / Face ID：主密码验证成功后，写入仅本设备、绑定当前生物识别集合的 Keychain 条目。后续启动可点击生物识别按钮；取消/失败后保留主密码入口。
- 设置中支持关闭快速解锁；更改主密码前删除旧的快速解锁凭证，之后需要重新启用。生物识别集合变化可能使条目失效，使用主密码重新设置。
- macOS 使用 Data Protection Keychain，不降级到不受生物识别保护的存储；是否具备可用设备、正确签名和 Keychain 权限，需要后续实机验证。
- 终端历史搜索：工具栏入口、Cmd+F / Ctrl+Shift+F、中文文本、大小写筛选、快照刷新和选中复制。仅搜索当前内存缓冲，不保存终端记录。
- 生命周期、生物识别取消/回退/后台返回、历史搜索、手机键盘布局回归均已通过。
- 新增终端外观：深灰、纯黑、浅色配色，字号 10–28；保存后更新所有会话，并在本机持久化。验证覆盖重启恢复、并发保存顺序、损坏设置和失败重试。

## 已实现

- macOS、iOS/iPadOS Flutter 工程及 Rust 原生构建、flutter_rust_bridge 调用链；未创建 Windows 或 Android 工程。
- 真实 SSH 密码及加密 OpenSSH 私钥认证；首次指纹确认、Keychain 保存信任、指纹变化阻断；确认与认证绑定同一连接。
- 多会话终端、增量 UTF-8 输出、窗口尺寸同步、复制粘贴及移动端辅助按键。
- 本机主机管理直接展示在桌面左侧；支持可折叠文件夹、新建空文件夹、按文件夹添加和编辑归类；保留标签、收藏、搜索及 SQLCipher 持久化。原有分组直接映射为文件夹。
- 会话移至右侧顶部横向标签栏，桌面高度 36 px；手机顶部 44 px，并通过左侧抽屉展示主机。关闭前面的标签时保留当前活动会话。
- 支持多层子文件夹和整棵分类树删除；删除时可选择保留全部主机到未分类，或删除全部主机；身份/密钥保留。主机随父文件夹层级缩进。文件夹重命名已实现；文件夹拖放移动待实现。
- 密码、私钥及私钥口令加密保存；左侧身份/密钥管理可复用用户名与凭证。单击主机无操作、双击直接连接，编辑为独立配置表单。
- 已实现主密码修改，以及独立密码的加密备份导出与保留现有数据的恢复。
- SFTP 目录浏览、新建目录、UTF-8 文本预览、文件上传下载；支持多文件上传、冲突选择、macOS 拖放、流式传输及临时文件保护。
- 连接取消、认证超时、输出背压及安全断开；iOS 进入后台时主动断开 SSH，不自动重放命令；保险库保持解锁。
- 多级跳板 P1-A：已保存主机有序路线（≤4 台跳板）、逐跳指纹/MFA、路线作用域信任键、握手即时取消、父链级联清理；保存/删除/备份/同步引用校验。跳板必须使用已保存身份。
- 身份支持“仅交互式”（不保存密码/私钥，每次由服务器询问）；默认与命名 HTTP/SOCKS5 代理、主机继承/直连/指定、分层 TCP/认证/目标测试。命名代理与绑定仅本机保存，不进入同步或业务恢复。
- 会话级本地 -L、远程 -R、动态 SOCKS5 -D 转发及本机保存规则；默认回环监听、非回环确认，断链清理与手动启停。
- 会话/视图分离的标签与嵌套分屏：标签拖动/重命名/关闭，水平/垂直/嵌套窗格、比例调整、焦点、拆回/关闭、拖拽落点合并。
- 主密码创建/解锁/锁定、本地 SQLCipher 保险库、旧 Keychain 主机和文件夹事务迁移；旧记录保留，不重复覆盖导入后的数据。
- iOS 后台保留保险库会话、覆盖导航弹窗的隐私遮罩；真机效果待验收。
- Apple CI 配置、固定依赖、构建说明和自动化测试。

## 本轮问题修复（2026-09-17）

- iOS 终端启用 xterm 软键盘删除检测，发送标准终端退格；真机键盘验证仍待完成。
- 备份操作按钮高度至少 48 px，按钮之间留 12 px，弹窗内容支持滚动。
- 备份恢复/导出与 SFTP 上传/下载先递归创建缓存父目录，再创建独立临时目录，修复首次使用或系统清理缓存后的 PathNotFoundException。
- 删除文件夹在 SQLCipher 事务中更新文件夹及主机；覆盖子文件夹，同时保留相似前缀的其他分类。

## 已执行的验证（标注本轮及沿用结果）

> 下表是 2026-09 至 2026-10-04 的历史汇总，数字与产物版本不代表当前 0.1.44；本轮结果见顶部“多级跳板 P1-A”。

| 项目 | 结果与范围 |
| --- | --- |
| `flutter analyze` | 本轮通过，无问题 |
| `flutter test` | 本轮 133 项全量通过，包含转发界面、操作成功/刷新失败状态及窄屏键盘测试；既有历史/排序测试有非致命点击命中提示 |
| Rust 格式检查、Clippy | 本轮通过；Clippy 使用 `--all-targets --locked -- -D warnings` |
| Rust 测试 | 本轮 40 项普通测试（含 29 项同步专项）、8 项真实 SSH/SFTP fixture 协议测试通过；最终字段完整性校验后重新执行全部普通测试 |
| 真实 Dart/Rust 转发桥接 | 本轮 1 项通过，65,537 字节半关闭往返、列表/停止/端口释放、远端 shell 退出和断开后拒绝创建 |
| 真实 Dart/Rust 保险库桥接 | 本轮 2026-10-04 的 1 项通过结果：片段增删改、导出私钥并使用系统 OpenSSH 验证、加载动态库、生成身份和提取公钥、身份关联保存、文件夹子树重命名与冲突保护、两种删除方式及相似前缀隔离、加密备份恢复、主密码修改、锁定和重新打开；使用独立临时数据库 |
| 本机 SSH 互通 | 临时 AsyncSSH 服务：错误指纹拒绝、错误密码、取消、加密私钥、保险库保存的密码/私钥直接认证、中文终端输入输出、尺寸调整 |
| 本机 SFTP 互通 | 1,048,577 字节二进制往返、内容一致、默认不覆盖、保留两次副本、原子替换、服务器拒绝替换后原内容保留、无残留 `.part`、断开 |
| `flutter build macos --debug --no-pub` | 本轮 0.1.27 (28) 成功，产物 `build/macos/Build/Products/Debug/W Term.app` |
| macOS 界面启动 | 前一版已启动并观察欢迎页、连接表单、宽屏侧栏；新增保险库原生界面尚待人工验证 |
| `cargo check --target aarch64-apple-ios` | 通过，iOS 设备目标核心交叉编译 |
| `flutter build ios --simulator --debug --no-pub` | 沿用 2026-09-18 成功结果；本轮未构建模拟器版本 |
| iOS 真机 Release IPA | 本轮 0.1.27 (28) 成功，产物 `build/ios/wterm-ios-0.1.27-28-unsigned.ipa`，需签名后安装；真机交互未验收 |

协议测试使用临时目录、生成密钥及本机测试凭证，没有读取用户 SSH 私钥或启用系统远程登录。协议测试通过不等同于完整 UI 或真实 OpenSSH 服务器兼容性验收。

## 尚未完成的验证

- macOS 界面完整“认证—终端—浏览—上传下载—断开”流程、Finder 拖放与沙盒文件书签、跨会话拖放隔离的原生 UI 验证；Keychain 持久化及重启后信任校验。
- 真实用户 Keychain 迁移及原生界面重启解锁、iOS 隐私遮罩、后台免解锁和生物识别的真机验证；Keychain 测试使用模拟实现。SQLCipher 的真实 Rust 和 Dart 桥接持久化测试已通过。
- iOS 模拟器启动后的交互验证、iPhone/iPad 真机签名部署和验证。
- 中文输入法组合输入、vim/tmux、触摸选择、外接键盘、旋转、分屏、后台前台切换。
- 多种 OpenSSH 版本、弱网、大文件、长连接、取消竞争及资源释放压力测试。
- 新增身份管理及备份的原生文件选择/保存/分享流程、窗口重启与真机交互验证。
- Release 构建、签名、公证、分发、远程 CI 实际运行。
- 至少四周日用验证。尚未开始，不能由自动化测试替代。

## 后续实施顺序

当前执行路线见 [ROADMAP.md](ROADMAP.md)，优先级为：

1. P1 连接闭环（多级跳板、认证/代理、三类转发与规则）代码已完成；真实 OpenSSH/代理/转发、签名真机与弱网验收列入 P2。
2. GitHub 加密同步：在协议、合并及持久化规则核心上实现密钥/恢复码、认证加密、冲突/仅本机界面、远端并发与回执核对，最后完成双端恢复。
3. SSH 连接能力：MFA、连接代理、多级跳板 P1-A、持久交互式身份与命名/逐主机代理 P1-B、三类转发与规则 P1-C 已交付；P1.5-A/B 标签与分屏已交付，下一批为 P1.5-C/D。
4. Apple 平台输入、Keychain、生命周期、性能、迁移和四周日用验证，验收后再进入 Windows。
5. Windows 复用同一核心与同步协议；完成增强计划后单独评估 Android。

SFTP 新功能暂停，递归下载/续传不在当前排期。当前原型尚未达到完整 V1.0；远程/动态转发、SFTP 增强、真实 OpenSSH/GitHub/双设备验收、真机输入与四周日用仍待完成。

保险库格式、迁移及当前限制详见 [VAULT.md](VAULT.md)。
