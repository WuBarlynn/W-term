# W Term 1.1.57 发布说明

W Term 1.1.57（构建 190）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64、Android 与 Ubuntu Linux x64 / arm64 版本。

## 重点修复

- AI 助手输入与执行：输入框支持直接按 Enter 发送（Shift+Enter 换行，中文输入法组合输入期间不会误发送，移动端键盘发送动作同样可用）；AI 执行的命令与输出不再插入对话流，只在后台终端记录中查看；后台终端执行成功后提示并可直接打开。
- DeepSeek 等思考模式修复：流式/非流式响应会捕获 `reasoning_content`（兼容 `reasoning` 字段），在工具调用后的 assistant 消息中原样回传，并在后续对话历史中保留，修复偶发的 `The reasoning_content in the thinking mode must be passed back to the API` 400 报错。
- tmux 会话面板：修复 `list-sessions` 分隔符导致列表为空的问题（解析真实制表符并兼容旧分隔格式），“no server running”显示为空状态而不是错误；新建/重命名/结束/批量结束后静默刷新，新建的会话可立即看到，定时刷新不再先显示转圈并隐藏已有会话。
- 后台终端未读逻辑：新增未读计数与已读标记；面板打开/处于活动状态时自动清除红点，面板隐藏时新命令才累计未读，清空记录同时重置未读；顶部按钮与侧栏标签红点均使用未读数。
- 系统监控交互与渲染：去掉首次加载整页转圈，CPU/内存/负载/根分区、实时占用、网卡流量、Top 进程与 Docker 卡片立即显示；指标、进程、Docker 并行独立读取，各分区数据到达即刷新，刷新期间静默保留旧数据。实时占用曲线增加 100% / 50% / 0% 纵轴与当前 CPU/内存百分比图例，鼠标悬停显示该时刻时间、CPU/内存实时百分比并高亮数据点。网卡流量改为对齐的“接口 / 下行 / 上行”表格。Top 进程过滤 `ps` 自身，避免临时进程误显示为 100% CPU。
- 界面说明文案精简：移除系统监控底部说明、旧监控对话框底部说明，并精简后台终端、AI 助手空状态与 tmux 面板头部文案，仅保留状态或功能描述。
- 右侧栏悬浮拉手：去掉拉手左侧凸出的竖条边框并修正裁切，改为干净的圆角悬浮按钮。

## 兼容性与升级

- 主机、文件夹、身份、标签、布局、保险库、同步数据与既有 AI 配置保持兼容；AI 设置中的旧配置继续可用。
- Android 自 1.1.21 起使用固定 release 签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载重装一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK，Linux（Ubuntu 24.04）提供 x64 / arm64 tar.gz。

## 验证

- Flutter 全量 481 项测试与 `flutter analyze` 通过（新增 AI 思考内容回传与历史保留、AI Enter 发送、后台终端未读状态、tmux 列表解析与新建刷新、监控分区渐进刷新/悬停提示/网卡表格/ps 过滤等测试）；Rust 核心本轮未改动。
- 主分支 CI `50719949866` 与标签工作流 `50722911621` 全部成功（validate、Windows、Android、Linux x64/arm64、apple-release、publish）；Release 附件共 9 项：macOS arm64 / Intel DMG、未签名 iOS IPA、Windows Setup EXE、Windows Portable ZIP、Android APK、Linux x64 / arm64 tar.gz 与 `SHA256SUMS.txt`。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部通过，`scripts/verify-release-artifacts.sh 1.1.57 190` 通过，IPA 版本 1.1.57 (190)，APK 含 classes.dex 与 arm64-v8a / armeabi-v7a / x86_64 的 `libapp.so` / `libwterm_core.so`（CI `apksigner` 固定签名校验通过），Linux 两架构 bundle / ELF / 版本字符串核对通过。

## 尚未完成的验收

D3 真机验收矩阵与 D2 端到端性能实验仍受硬件/环境限制未执行，详见 `docs/DEVICE_ACCEPTANCE.md` 与 `docs/PERFORMANCE_NOTES.md`。AI 思考模式、tmux、后台终端未读与系统监控交互已由 Flutter 自动化测试覆盖，但真实模型接口、真实 SSH/tmux/Docker 会话与各平台桌面/移动端窗口交互仍需实机验收。
