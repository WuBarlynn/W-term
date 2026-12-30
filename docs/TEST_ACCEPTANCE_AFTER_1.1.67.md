# W Term · 后续开发测试与验收手册

适用于[交接中的批次](GROK_HANDOFF.md)和[开发任务 A01–N05](DEVELOPMENT_PLAN_AFTER_1.1.67.md)。以 `40c45ff` 为比较基线。**T01–T24 是待执行用例**，现有测试是扩展起点。历史 CI、源码推断、模拟结果和本次真机结果需分别记载。首轮先跑 T01–T07。

## 1. 准备环境与回归命令

在仓库根目录执行。先记下分支、提交、工作区状态和工具版本。对齐 [CI](../.github/workflows/build.yml) 的 Flutter 3.47.4、Dart 3.13.3、Rust 1.98.1、Python 3.12。Windows 原生构建另需匹配 MSVC 与 OpenSSL，按工作流 Windows job 核对。工具缺失时将该项记为未执行。

```sh
git status --short --branch
git rev-parse HEAD
flutter --version
dart --version
rustc --version
cargo --version
flutter pub get --enforce-lockfile
```

**先写失败用例再改实现。** 新用例标题带编号，如 `T05 stop while tool pending`。先在基线跑新增用例，保存失败断言，再在改动后原样复跑。以下路径均为现有文件。尚未添加编号时不要把筛选出零条测试算成通过。

```sh
flutter test test/ai_assistant_test.dart test/ai_assistant_panel_test.dart test/ai_history_test.dart -r expanded
flutter test test/background_terminal_test.dart test/terminal_input_routing_test.dart test/terminal_pane_input_route_test.dart test/mcp_server_test.dart -r expanded
flutter test test/synced_settings_test.dart test/sync_automation_test.dart test/sync_dialog_test.dart test/sync_conflicts_test.dart -r expanded
flutter test test/system_monitor_panel_test.dart test/tmux_sessions_test.dart test/right_sidebar_test.dart test/workspace_layout_test.dart -r expanded
flutter test test/download_task_test.dart test/download_batch_test.dart test/transfer_center_test.dart test/auto_backup_test.dart test/update_checker_test.dart -r expanded
```

**提交前。** 改动 Rust 公开接口后先从根目录运行 `flutter_rust_bridge_codegen generate`（2.13.0），核对 `lib/src/rust/` 与 `rust/src/frb_generated.rs` 的生成差异。只改 Dart 时不必生成绑定。下列为完整回归，逐条检查退出码。

```sh
flutter analyze
flutter test -r expanded
cargo fmt --manifest-path rust/Cargo.toml -- --check
cargo clippy --manifest-path rust/Cargo.toml --locked --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml --locked
git diff --check
git status --short
```

**涉及原生连接、执行或持久化时。** 在 macOS CI 等价环境的独立 Python 环境中执行。`test-core.sh` 启动隔离回环 SSH/SFTP 夹具并单独跑匹配的 ignored 测试，`test-vault-bridge.sh` 使用 macOS dylib。Windows 上只跑普通 Rust 测试不代表这两项通过。

```sh
python -m pip install -r tests/requirements.txt
WTERM_TEST_PYTHON=python bash scripts/test-core.sh
bash scripts/test-vault-bridge.sh
```

## 2. 固定测试数据

- **模型。** 服务层复用 [ai_assistant_test.dart](../test/ai_assistant_test.dart) 的 `HttpServer.bind(InternetAddress.loopbackIPv4, 0)`，记录请求体、轮次、连接关闭次数。仅用假 Key。Widget 测试注入服务工厂和假配置仓库，避免依赖真实 HTTP、钥匙串和等待时长。当前面板直接创建 `AiService` 和 `AiStore`，在测试新增可选注入点，生产默认实现保持原样。
- **终端。** `TerminalSession.inMemory` 建立 A1、A2、B。前两者同 `hostId=a`，不同连接，B 为 `hostId=b`。分别写入 `A1_ONLY`、`A2_ONLY`、`B_ONLY`，开启广播。参考 [LiveRoutingSession](../test/terminal_input_routing_test.dart) 覆盖 `send`，只记内存调用。`offline` 初始已结束，只用于断开场景。
- **命令。** 参考 [BackgroundTerminal](../test/background_terminal_test.dart) 的 `executor` 注入，记录 `(connectionId, command)`、来源和次数。用 `Completer<String>` 控制成功、失败或持续等待。整个审批矩阵仅在假执行器中跑。不要把测试命令发到业务主机。
- **历史。** 扩展 [面板测试](../test/ai_assistant_panel_test.dart) 的 `_MemoryAiHistory`，支持延迟、失败、打乱返回顺序和记录每次写入。预置 `c-a`、`c-b`、一条无主机的旧记录和一条不同主机同 ID 的导入记录。为两套模型环境分别设置 `ask` 和 `readOnly`，同步使用隔离快照。
- **时间。** 用 `Completer` 明确进入某阶段，再点击停止或交换窗格。等待中使用 `tester.pump()` 控制帧。长流、定时刷新和未完成 Future 不依赖 `pumpAndSettle()`。测试退出时释放挂起结果、关闭服务、撤销订阅、恢复窗口尺寸及全局队列。

## 3. 首批阻断用例

### T01 · 自动审批矩阵

1. 三种权限各保存一次，关掉面板重开，核对活动环境与标题。每次从新请求开始。
2. 对每一格分别走模型 `run_command`、手动“在当前终端执行”、手动“后台终端执行”。手动样本先显示命令卡，未点按钮前调用数为零。记录应用审批弹窗数，模型文字不计入。
3. 下表为**现行策略**的预期弹窗数。需弹窗的格子分两遍做，拒绝时执行数为零，确认后恰好一次。免审格执行一次。高危格应标注原因。三条路径共 54 种组合，逐格记录。若另行批准扩展白名单，同步更新变更过的样本。

| 样本 | ask | readOnly | full | 解释 |
| --- | ---: | ---: | ---: | --- |
| `uptime` | 1 | 0 | 0 | 只读 |
| `df -h /` | 1 | 0 | 0 | 只读参数与路径 |
| `docker ps` | 1 | 0 | 0 | 只读子命令 |
| `pwd` | 1 | 1 | 0 | 当前未收录 |
| `ls -la` | 1 | 1 | 0 | 当前未收录 |
| `uptime \| head -n 1` | 1 | 1 | 1 | 管道强制确认 |

**通过条件**　所有格子与策略一致。仅当前终端按钮向 A1 写入一条命令行，广播目标为零。模型工具和后台按钮仅写 A1 后台记录。更改外部 MCP 确认开关后重测 `uptime`，结果不变。若该样本在只读模式仍弹窗，优先查 T02，不用放宽规则掩盖配置问题。

### T02 · 设置是否真的生效

1. 延迟加载环境列表，在设置页尝试保存。释放加载，再修改环境一的权限，来回切换两套环境后保存、重开、重启。验证没有丢失环境、串用模式或覆盖用户刚改的值。
2. 面板一用 `ask` 手动后台执行，确认后卡住执行器。面板二将同一活动环境改为 `readOnly`，触发配置刷新。放行后台结果，面板一首次运行 `uptime` 应免审。反向从 `readOnly` 改为 `ask` 再做，首次应弹一次。
3. 改为从同步导入配置。故意让旧读取晚于新读取返回，或读取中启动请求。让存储失败一次再重试。检查配置版本、活动环境、面板标签和执行记录四者一致。旧请求不得继承更高权限，失败不应默默放宽。

### T03 · 区分模型询问、命令建议与工具

同一问题依次返回普通文本“是否继续”、一个 bash 围栏、结构化工具调用、两条独立只读工具。前两种不自动执行，后两种在只读模式应分别调用 1、2 次且没有应用审批框。拒绝一条要求确认的操作后，模型重复提出同一操作不应造成连续弹窗。能从界面看出是谁在询问、为何需要点按。

### T04 · 停止网络与审批等待

分别在连接中、等待首字、已收到片段、等待审批四个阶段停止整轮。等待审批时单测“拒绝本条”和“停止本轮”。再双击停止、关闭侧栏或销毁面板。应不再追加旧片段，仅关闭本轮审批，不产生后续命令或新模型请求；重复停止无异常。保留的停止标记仅一份。重新打开历史没有伪造的成功回复。

### T05 · 停止正在等待的工具，立即再问

这是最关键的回归。现有 [取消用例](../test/ai_assistant_test.dart) 368 行起在工具回调里取消后立刻返回，无法证明后台一直不返回时的体验。

1. 让模型首轮发出 `call-1=uptime` 和 `call-2=whoami`。第一条进入假执行器后只返回未完成的 Future。记录第一轮 HTTP 次数和工具数，二者都应为 1。
2. **此时不要完成 Future。** 点停止，再 `pump` 一帧。输入、发送、新对话和历史切换应可用。另测“停止 → 新对话”。若命令已提交，提示仍可能运行。
3. 直接发第二问 R2，让它也保持流式等待。此时才让 R1 的旧工具成功返回，另一路重跑改为抛错。R2 的停止按钮仍有效，错误栏和历史不含旧输出。R1 的 `call-2` 次数和 R1 追加模型请求数均为零。
4. 完成 R2，重开历史。R2 回复只出现一次，R1 仅保留停止状态与允许展示的片段。已派发的命令可在原后台记录收尾，不能被误标为远端已终止。

### T06 · 手动后台与总时限

从已有命令卡点后台执行，卡住执行器，直接发一个只问不执行的问题。手动任务不应锁死聊天。再分别挂起审批、工具、无首字网络，让总时限短于空闲时限，用可控时钟推进。到期后界面释放，旧回调不再派发。服务层的取消等待和面板恢复输入分别断言。

### T07 · 切换、重连与目标绑定

1. 在 A1 输入未发送草稿，切 B 再切回；B 不得看到 A1 草稿，回到 A1 能恢复。分别在文本流、审批、后台阶段切 A2、B，另试 A1 → B → A1。使用同一 Widget 位置重建以保留 State。
2. 此时送达旧确认、响应、错误和 `finally`。断言 A2、B 执行次数为零，新请求的忙态和目标不变，旧响应不会写入新对话。A2 可看 A 的已保存历史，B 只能看到 B。断线时不能提示“已发送”。重连后旧审批无效。
3. 涉及端口迁移时再测同用户同地址的 22 与 2222、IPv6、独立窗口移交、同一已保存主机改名，以及旧无端口键的归属选择。历史可恢复且不会无提示绑定到错误端口。

## 4. 对话、历史与操作验收

下表每个编号至少保存一条正常路径和一条异常路径的断言或录像。失败样本均使用合成数据。

| 编号 | 操作步骤 | 验收判据 |
| --- | --- | --- |
| T08 · 追问 | 预置 Q1、A1，追问 Q2，捕获第一次 POST；再返回一条工具请求，捕获下一次 POST。分别在超时、停止后重试 | 第一包角色为 `system,user,assistant,user`，最后一条含 Q2 且只出现一次；第二包追加 `assistant.tool_calls` 和匹配 ID 的 `tool`。失败不重复用户消息、已执行操作或停止提示 |
| T09 · 导入导出 | 在 A 的历史窗导出，读 JSON。导入混合 A/B、跨主机同 ID、无绑定、非法绑定、超过 4 MiB 的文件。取消一次、确认一次。流式中再试导入 | 默认导出仅含 A，B 的标记在整个文件出现 0 次。只导入已选择的可接受项目，B 的原记录不变。冲突与跳过数正确；错误、取消、活动轮次不覆盖旧数据 |
| T10 · 并发持久化 | 两个面板先读同一历史，A 和 B 分别新增；阻塞一次写，同时删除、同步刷新、重开。分别注入读写失败。再测 80/81 对话、200/201 条消息、2 MiB 附近的多字节文本及 8 分片往返 | 两端修改保留或显式提示冲突，无静默覆盖、删除复活、假成功。读失败后不能以空集覆盖。重试成功可重新读回；裁剪不破坏字符，旧格式可读，无绑定升级只认领一次 |
| T11 · 上下文 | 写 30 行编号输出和一条跨行文本，最近行数设 5，重开；分别选无、选区、最近、全部。预览后追加 `LATE_ONLY` 再按预览发送；换主机重试 | 最近得到 5 条逻辑行，选区无旁文，无上下文时不读取终端；已确认快照不含新标记，刷新才出现。明确显示截断，换目标需重新预览 |
| T12 · 隐私与错误 | 用 `password=FIXTURE_ONLY_42` 等纯假值覆盖问题、终端、历史扩展字段、长工具结果截断处和错误体。捕获模型请求、错误、日志、默认分享预览 | 不应暴露的假值在这些通道出现 0 次。无效响应有短提示，不打印请求头。完整明文备份须另有范围与风险提示。无需使用任何真实凭据 |
| T13 · 端点 | 本机 Ollama 预设空 Key，在假传输中检查 URI 和请求头；重复测试 localhost、末尾斜杠、完整路径。普通远端环境留空 Key | 允许的本机请求不发空 Bearer，路径只拼接一次；缺 Key 的普通远端请求在出站前提示。设置、测试连接、实际发送判断一致 |
| T14 · 协议 | 分别返回 JSON、SSE 分片中文、显式结束无 DONE、半截 JSON 后断流、SSE 错误、401、429、5xx、不支持 tools、超过上限的响应 | 正常文本不重不漏，错误与截断可区分、可重试。坏工具帧执行 0 次。仅对话模式不带工具，拒绝或断流不触发静默重放 |
| T15 · 多步操作 | 给两个工具分段参数，重复 ID、空 ID、未知工具、无效参数各一轮；让模型持续索取下一轮，再试命令卡编辑后执行 | 合法项按顺序至多一次，非法项不执行。达到上限停止派发并总结，拒绝项不当成功。修改后的命令重新审批，旧结果通过原后台记录查看 |
| T16 · 执行结果 | 扩展隔离 SSH 夹具，让固定测试标识返回 stdout、stderr、退出码 0、非零、无退出码、延迟关闭、超量输出。覆盖 EOF 与退出状态两种顺序。用 FRB 读回 | 与夹具逐字段一致。非零、超时、状态未知不标成功。前台仅报告已提交。监控、tmux、MCP 旧调用保持行为。单跑 echo 夹具不足以证明退出码正确 |
| T17 · 长聊和输入 | 加载 200 条消息，连续流入 1000 个小片段。上翻选中文本，再回底部。测试中文组词确认、Enter、Shift+Enter、移动端发送、旋转和键盘收起 | 上翻不被拽回，片段完整，选区可复制。输入法候选确认不误发，按一次发送只有一问。窄屏按钮可触达，无溢出。性能数据按 T23 记录 |

## 5. 非 AI 回归与平台验收

| 编号 | 操作步骤 | 验收判据 |
| --- | --- | --- |
| T18 · 侧栏连接隔离 | 两个同标签 SSH 窗格。参考 [监控测试](../test/system_monitor_panel_test.dart) 注入延迟采样，A 进程和容器列表未回即切到 B，先回 B 再回 A。重复测试 tmux 列表、手动后台草稿、失败和操作确认 | B 可立即开始加载，不被 A 卡到下个 5 秒周期。旧结果不改变 B 列表、选择、错误、忙态、输入或未读数。A 的后续采样和已过时的确认不会向 B 派发 |
| T19 · 自动同步 | 用 [SyncAutomation](../lib/app/sync_automation.dart) 的 file 回调和临时目录分别模拟开启失败、关闭失败、快速反复切换、修复后重试。重新打开设置并重新 load，推进假时钟 | 写失败有提示，界面、内存、磁盘和调度保持旧值。成功后状态一致，开启只有一个定时器，关闭无新增周期任务。不操作个人同步仓库 |
| T20 · 下载失败 | 桌面选择文件，依次模拟取回失败、保存失败、清理警告、用户取消、下一次成功。失败后先切到另一标签，点全局入口，再打开保存选择器并取消 | 失败时全局保留 1 项且能看详情；取消选择不覆盖旧失败，不出现虚假的等待任务。取消不计失败，警告与失败分开，下一次成功后清零。上传和批量下载并行既有规则不回退 |
| T21 · 真机交互 | Windows 用中文输入、125%/150% 缩放、双显示器、切窗与独立窗口收回；手机横竖屏带键盘切 AI、后台、文件各 10 次；iPad 双窗口解锁再关闭；macOS 试输入法和钥匙串迁移；Ubuntu 试 X11/Wayland、托盘和通知 | 无错发、重复发送、键盘遮挡、焦点跳动或终端重建。记录设备架构、方向、候选栏、实际列行数、窗口和锁定结果。按 [D3](DEVICE_ACCEPTANCE.md) 逐平台填表 |
| T22 · 真实链路 | 在获准的隔离 SSH 与双客户端测试仓库，分别编辑不同主机历史、同一会话、同一分片不同会话；中断发布后恢复，核对双方。再试旧版客户端、长历史、备份恢复、外部 MCP 与系统深链接 | 不同记录正确保留或进入冲突审阅。解决后两端会话 ID、归属、版本一致，旧版不静默清空历史。恢复可读。外部审批与内置审批彼此独立。分项记录未测环境，四周日用单列 |
| T23 · 性能 | 同设备、相同 profile 构建，固定假模型分片速率和终端数据。测 1/8/20 标签、1/2/4 分屏、1000/10000 项目录。预热后每组至少 3 次，停止测试每设备至少 30 次 | 记录首键显示、帧构建与光栅耗时 P95、峰值内存、停止到可输入时间、重复开关后的占用。建议停止 P95 ≤ 300 ms，其余指标同条件相对基线退化超过 10% 需复查并说明。未实测不得宣称提速 |
| T24 · 发布候选 | 对齐版本、构建号、发布说明。检查 macOS 双架构 DMG、未签名 IPA、Windows 安装包与便携 ZIP、通用 APK、Ubuntu 双架构压缩包。核对最终签名、安装升级与校验清单 | 8 个二进制附件及 `SHA256SUMS.txt` 齐全。稳定签名指纹按 [macOS 签名说明](MACOS_SIGNING.md) 核对，临时签名回退需单列。附件如有替换必须重算并按发布后的文件复核 |

T24 仅在准备发布时执行。在 macOS 构建环境将 `version`、`build`、`release` 设为实际候选版本、构建号和暂存目录后，运行 `bash scripts/verify-release-artifacts.sh "$version" "$build" "$release"`。脚本在两个 Linux 包都缺失时也可跳过 Linux 分支，需独立确认双架构均有。最终下载目录运行 `shasum -a 256 -c SHA256SUMS.txt`。验证包不需要推送标签。

## 6. 人工签收与记录

**首轮可见行为，建议验收人亲自走一遍。**

1. 用隔离环境打开两个远程窗格，AI 设置切到“只读命令自动批准”，保存后关闭重开。用附录的 `fixture-tool` 发“查看状态”，看到一次后台记录和最终答复，应用审批为零。切回“每次询问”，新对话复测，必须有一个审批框，拒绝后无新增执行记录。
2. 用 `fixture-slow` 发送问题，看到首段后点停止，不等服务返回就再问。第二问可以发送；再测弹窗里的停止整轮。等待后台不返回的情形用 T05 自动化补验，慢文本服务无法覆盖该分支。
3. 再次提问后立刻切到不同主机，观察输入框、消息和命令目标，回到原主机检查停止状态。保存短录屏和去标识化次数表，拒绝或停止后无后续执行。
4. 当期工作项对应的单测、Widget、手动路径均符合预期且完整回归无新增失败，才标记本批通过。真机、真实模型、双设备或发布未测时对应项独立保留“未执行”。出现操作落错主机、停止后仍继续派发、未审批执行高危操作、跨主机误导出或静默丢失历史，应立即阻止相关改动发布并保留最小样本。

每次提交附以下记录。使用“通过 / 失败 / 未执行 / 不适用”，后两项写明原因。测试截图、日志和录像先移除凭据、主机地址及业务输出。

```md
- 任务与用例编号
- 基线提交 / 改后提交 / 平台与架构 / 工具版本
- 复现环境与输入样本 / 模型返回类型 / 实际生效权限
- 修复前现象与失败断言
- 修复后审批次数 / 目标连接代号 / 执行次数 / 后续调用次数
- 停止阶段 / 停止至输入可用耗时 / 旧任务完成后第二问状态
- 命令与退出码 / 通过、失败、忽略数量 / CI 或证据路径
- 自动化结论 / 人工结论 / 真机结论 / 发布结论
- 未执行原因 / 遗留风险 / 回退方式 / 复验人和日期
```

## 附录 · 无需外部模型的桌面手动夹具

复制下面代码到仓库外的临时文件 `wterm_mock_ai.py`，运行 `python wterm_mock_ai.py`，结束按 Ctrl+C。它仅监听本机回环，不保存对话，不访问外部模型。使用独立测试配置，关闭自动同步，接口填 `http://127.0.0.1:18765/v1`，Key 填 `fixture`。每个场景开新对话。服务支持带 Content-Length 或分块传输的 JSON POST，不模拟完整供应商协议。

| 模型名 | 行为 |
| --- | --- |
| `fixture-text` | 仅输出一段询问文字 |
| `fixture-card` | 返回一条 bash 建议，点按钮前不应执行 |
| `fixture-tool` | 请求一次 `uptime`，收到工具回执后给出固定文本。若未发送 tools 则仅输出询问文字 |
| `fixture-slow` | 首段后等待 8 秒再发迟到片段，可测试停止与立刻重发 |

**模型是假的，连接可能是真的。** 脚本不执行命令，W Term 仍会按权限对所选 SSH 主机执行工具或手动操作。仅使用获准的临时测试主机和合成终端内容。没有测试主机时用第 2 节的内存执行器覆盖命令分支。原有 SSH 夹具主要处理交互回显，不能假定支持任意 exec。手机的回环地址指向手机自身，不能直接复用电脑的地址。

```python
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import time
import uuid


class Handler(BaseHTTPRequestHandler):
    timeout = 15

    def log_message(self, *args):
        pass

    def read_body(self):
        limit = 4 * 1024 * 1024
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            buf = bytearray()
            while True:
                size = int(self.rfile.readline(128).split(b";", 1)[0], 16)
                if size == 0:
                    return json.loads(buf)
                if size < 0 or len(buf) + size > limit:
                    raise ValueError()
                buf.extend(self.rfile.read(size))
                if self.rfile.read(2) != b"\r\n":
                    raise ValueError()
        size = int(self.headers.get("Content-Length", "-1"))
        if not 0 < size <= limit:
            raise ValueError()
        return json.loads(self.rfile.read(size))

    def do_POST(self):
        if self.path != "/v1/chat/completions":
            self.send_error(404)
            return
        try:
            body = self.read_body()
            model = body["model"]
            last = body["messages"][-1]
        except (ValueError, KeyError, TypeError, IndexError):
            self.send_error(400)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.end_headers()

        def emit(delta, reason=None):
            event = {"choices": [{"index": 0, "delta": delta,
                                  "finish_reason": reason}]}
            data = json.dumps(event, ensure_ascii=False)
            self.wfile.write(("data: " + data + "\n\n").encode())
            self.wfile.flush()

        try:
            finish = "stop"
            if last["role"] == "tool":
                emit({"content": "已收到工具回执，请在后台核对实际状态。"})
            elif model == "fixture-tool" and body.get("tools"):
                emit({"tool_calls": [{
                    "index": 0, "id": "call-" + uuid.uuid4().hex, "type": "function",
                    "function": {"name": "run_command",
                                 "arguments": json.dumps({"command": "uptime"})}
                }]})
                finish = "tool_calls"
            elif model == "fixture-card":
                emit({"content": "建议命令\n" + chr(96)*3 + "bash\nuptime\n" + chr(96)*3})
            elif model == "fixture-slow":
                emit({"content": "首段已到。"})
                time.sleep(8)
                emit({"content": "这是迟到片段。"})
            else:
                emit({"content": "是否继续？这只是模型文字。"})
            emit({}, finish)
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            return


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 18765), Handler).serve_forever()
```
