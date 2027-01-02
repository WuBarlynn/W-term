# W Term 计划完成后交接

核对日期：2027-01-02（Asia/Shanghai）。本文记录 1.1.68 落地、打标签、自动发布与产物核验结果。判断 CI 只看各 job 的 `conclusion`；`cancelled`、`skipped`、`queued`、`in_progress` 都不算通过。

## 发布结果

| 项目 | 值 |
| --- | --- |
| `main` SHA | `f9bc3435ae44db035651f840543ce1e439e14f69` |
| 版本 | 1.1.68（构建 201） |
| 标签 | `v1.1.68`（附注标签，指向上述 SHA） |
| Release | https://github.com/WuBarlynn/W-term/releases/tag/v1.1.68 |
| 发布时间 | 2027-01-02 19:20:21（Asia/Shanghai） |
| 主分支 CI | [53284047002](https://github.com/WuBarlynn/W-term/actions/runs/53284047002) |
| 标签工作流 | [53287204331](https://github.com/WuBarlynn/W-term/actions/runs/53287204331) |

打标签前再次确认：`main` 仍是 `f9bc3435ae44db035651f840543ce1e439e14f69`；`v1.1.68` 当时不存在。主分支 run 中 `validate` job `165013139250`、`windows`、`android`、`linux / Linux x64`、`linux / Linux arm64` 的 `conclusion` 均为 `success`。该 run 里 `publish` / `linux / publish` / `apple-release` 为 `skipped`，这只说明非标签推送不发布，不能当成发布成功。

## 标签工作流 job 结论

| Job | Job ID | conclusion |
| --- | --- | --- |
| validate | 165023261357 | success |
| windows | 165023261060 | success |
| android | 165023261624 | success |
| linux / Linux x64 | 165023261376 | success |
| linux / Linux arm64 | 165023261427 | success |
| apple-release | 165023261421 | success |
| publish | 165030284374 | success |
| linux / publish | 165024738407 | skipped |

`linux / publish` 在标签推送里也会跳过：`.github/workflows/linux.yml` 仅在传入 `release_tag` 时运行该 job，而 `build.yml` 调用 Linux 工作流时没有传这个输入。Linux 包由顶层 `publish` job 一并上传。1.1.67 成功发布的标签 run [51519387745](https://github.com/WuBarlynn/W-term/actions/runs/51519387745) 同样是 `linux / publish` = `skipped`、`publish` = `success`。本次没有把这次 `skipped` 当成发布成功；发布成功以 `publish` job `conclusion=success`、Release 非草稿、以及下面 9 个资产核验为准。

标签 `validate` 中 “Build macOS preview / Build iOS simulator preview / upload apple-preview” 按工作流条件跳过，job 本身 `conclusion` 仍是 `success`。

## 产物列表

Release 共 9 个附件（含 `SHA256SUMS.txt`）。重新下载后 `shasum -a 256 -c SHA256SUMS.txt` 全部 OK，并执行 `scripts/verify-release-artifacts.sh 1.1.68 201`，输出 `Release artifacts verified: 1.1.68 (201)`。

| 文件 | 大小（字节） | SHA-256 |
| --- | --- | --- |
| `wterm-macos-1.1.68-201-arm64.dmg` | 33111278 | `16763ba43c3c96f0a9541e85728989b2e88b463b647b4598c5670f151e7c35bc` |
| `wterm-macos-1.1.68-201-intel.dmg` | 35181126 | `a191308d04ea2dd8da2bfdcefa86fb1b8ba96d205eccf549ed8015fe420616fd` |
| `wterm-ios-1.1.68-201-unsigned.ipa` | 28072342 | `deda3c7ab50ac4b2d08922c818412fa733905b1e67e302beb2cfbb16b686a3f8` |
| `wterm-windows-1.1.68-201-setup.exe` | 28487381 | `60d78bfb3315aee31ddcdf60e2983345c03e7025bfd62d0a3ba85ab4d90ce1d1` |
| `wterm-windows-1.1.68-201-portable.zip` | 36198018 | `c2c039fd6680971b6ca1d724dcdcae7894f9dd91955388c9a93c4616bc04cda7` |
| `wterm-android-1.1.68-201.apk` | 146693789 | `a11c4d75627fcb95f0a608d41e4378f38b0eedd1c199bc17b86a2be215d388ae` |
| `wterm-linux-1.1.68-201-x64.tar.gz` | 31417076 | `8cf3a61dacd2b7ddbfd20bd7436fc5c905dc1223440e3271a5cc6a7dacd07306` |
| `wterm-linux-1.1.68-201-arm64.tar.gz` | 30958897 | `ce6560fcdec114e6a37063b0d0e1d97d73c9e0ef7c11198055d64a0d91ac5125` |
| `SHA256SUMS.txt` | 800 | `650d1a7703641bf1f1f142dd2cb3cdbe3312a9f47ff514248c2b4d4d83146785` |

补充核对：

- IPA：`CFBundleShortVersionString=1.1.68`，`CFBundleVersion=201`，`CFBundleIdentifier=dev.wterm.wterm`。
- APK：含 `classes.dex`，以及 `arm64-v8a` / `armeabi-v7a` / `x86_64` 的 `libapp.so` 与 `libwterm_core.so`。签名证书 SHA-256 为 `22:AF:14:BD:CC:5E:CA:E7:27:6E:63:2A:65:41:8A:45:CF:0B:7E:62:B8:8B:55:87:8B:69:38:5F:59:99:AC:C7`，与 `scripts/android-signing-fingerprint.txt` 一致。标签 android job 的 “Verify stable APK signature” 也打印了同一指纹。
- macOS DMG：版本 1.1.68 (201)，架构分别为 `arm64` 与 `x86_64`，`codesign --verify --deep --strict` 通过。仓库未配置 `MACOS_SIGNING_CERT_P12` / `MACOS_SIGNING_CERT_PASSWORD`，CI 使用临时自签身份。Authority 显示 `W Term Vault Code Signing`，但 leaf 为 `a0fbc3f2c3cfc978f0df4fe8c1b283cd6b5739cf`，不是稳定证书 leaf `df8e0619fa950313da156675f69c72e0f54f76a9`。本次按标签工作流自动发布，没有在发布后替换为本机稳定签名 DMG。

## 已落地的分支

下列提交都已是 `main` `f9bc3435ae44db035651f840543ce1e439e14f69` 的祖先。GitHub 上 PR #4–#12 在核对时仍显示 open，因为落地方式是把提交合入 `main`，不是点 GitHub 的 Merge 按钮。

| 来源 | 分支 | 核对时 head |
| --- | --- | --- |
| PR #1 | `cursor/ai-approval-stop-bind-1c1c` | `4cea44b3bc3d6fad40d51ae081fbfe25a4667a82` |
| PR #2 | `cursor/ai-history-context-sync-1c1c` | `7767dae0664ee72b4347c0911bc5379fd2d465ae` |
| PR #4 | `cursor/ai-history-tools-perf-600e` | `b61d06f4968ebfcb9f598c75d40d98e243b0120b` |
| PR #5 | `cursor/ai-retry-import-edit-600e` | `80193e6b385733933e55d81d41316830a7cf6651` |
| PR #6 | `cursor/ai-readonly-resend-600e` | `a3a53344226ab81df7a44e800a362f7cb41c16b4` |
| PR #7 | `cursor/ai-scope-persist-600e` | `b4a1a12a5dd888e81d5506eb7e51dc443a9a178f` |
| PR #8 | `cursor/ai-remaining-gaps-1c1c` | `f924fea20f32d56f5bcebb991d577c5800b74521` |
| PR #9 | `cursor/ai-command-fixture-1c1c` | `94b09d6e08484e8bc53ed6a2c174383ec7bf529f` |
| PR #10 | `cursor/ai-target-recheck-600e` | `1ebad30379ea606bd7291c294c6059f71da051c4` |
| PR #11 | `cursor/ai-acceptance-gaps-600e` | `e504c042a3a272008e69e28b6e85043804772b88` |
| PR #12 | `cursor/ai-remaining-tests-600e` | `451c58c9ded38f15d2356577956d998a9db2d40f` |
| 验收矩阵分支 | `cursor/ai-widget-matrix-1c1c` | `d33cce05045b8d552d0a2f62be8d4653547def83` |

## 未能验证的项目

当前环境没有可用的 Windows x64、iPhone/iPad、Android、Ubuntu 桌面真机，也没有隔离弱网或双设备同步环境。下列项目保持未完成，不以 CI 构建、模拟器或单元测试替代：

- **D3**：`docs/DEVICE_ACCEPTANCE.md` 真机验收矩阵，各平台真机流程仍为未执行（环境受限）。
- **N04**：真机与多端，包括 Windows 中文输入和双窗格、手机横屏带键盘、双设备不同主机对话并发修改、后台切换、恢复、多窗口和签名升级。
- **N05**：性能实测，包括多标签、目录和同步的设备帧耗时、内存、首键和停止延迟。
- 真实模型、真实 GitHub 双设备同步、至少四周日用。
- macOS 稳定证书签名与 Gatekeeper 更新替换：本次 Release 的 DMG 是 CI 临时证书。

Cloud Term 云账号、团队、Gist/S3 与 Web 端仍按既有决定暂缓。
