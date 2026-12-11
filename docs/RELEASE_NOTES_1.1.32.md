# W Term 1.1.32 发布说明

W Term 1.1.32（构建 165）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 新增可选“远端动态补全”，默认关闭。启用后，输入 `git checkout/switch/merge/rebase` 或 `docker start/stop/restart/rm/exec/logs/inspect/stats/pause/unpause/kill` 时，在静态补全之外提示远端分支或容器名。
- Git 查询通过 `git -C <终端上报目录>` 执行，目录使用单引号安全转义；没有 OSC 7 当前目录时不查询，避免误用主目录仓库。
- 远端命令为固定只读查询：分支使用 `git for-each-ref`，容器使用 `docker ps -a --format`；用户输入只用于本地前缀过滤，不会拼入远端命令。
- 查询每个终端同一时间最多一个，结果或失败缓存 30 秒；断线、超时或命令不存在时静默回退到现有历史/内置补全，不影响手动输入。
- 设置随 GitHub 加密设置同步；关闭命令补全时动态补全开关不可用。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。旧版设置数据缺少动态补全字段时默认为关闭。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 407 项测试与 `flutter analyze` 通过，新增动态查询解析、拒绝规则、目录转义与设置持久化测试。
- Rust 本轮未改动。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

真实 SSH 主机的 Git 仓库、远程容器列表、慢响应与断线回退仍需设备验收；动态补全不会替代远端 shell 自身的 Tab 补全。Windows 真机输入与自动更新、Apple 生物识别、iPad 多窗口、Android 生物识别/应用内安装、双设备 GitHub 同步、弱网与长期日用仍未执行。
