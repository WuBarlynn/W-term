# W Term 1.1.37 发布说明

W Term 1.1.37（构建 170）提供 macOS Apple Silicon / Intel、iOS/iPadOS、Windows x64 与 Android 版本。

## 重点改进

- 修复 Windows 自定义关闭按钮约 3 秒卡顿：按钮不再调用 `windowManager.close` 走 `WM_CLOSE → preventClose → Dart` 往返，而是直接打开退出确认。
- 确认退出后 Windows 先隐藏窗口再销毁，避免引擎与会话清理的几秒被用户看到；保存布局仍发生在隐藏前，失败时窗口不会消失。
- “取消 / 直接退出 / 保留布局并退出”行为不变；直接退出仍使用 `destroy`，不会再次触发关闭拦截。
- Alt+F4、系统菜单关闭等原生关闭路径仍由 `onWindowClose` 处理，取消与布局保存逻辑保持一致。
- 结合 1.1.36，Windows 标签栏空白可拖动窗口；仅当指针移动超过 4 px 才启动原生拖动，单击不会吞掉第二次点击。
- 标签栏空白双击使用系统 300 ms 双击判定最大化/还原，与侧栏顶部行为一致。
- Linux 无当前交付窗口工程。

## 兼容性与升级

- 主机、文件夹、标签、布局、保险库与同步数据保持兼容。
- Android 从 1.1.21 起为固定签名，可直接覆盖升级；1.1.20 及更早版本需先备份并卸载一次。
- macOS 更新包按架构区分，Windows 提供安装包与便携 ZIP，iOS 为未签名 IPA，Android 为固定密钥签名的通用 APK。

## 验证

- Flutter 全量 410 项测试与 `flutter analyze` 通过。
- Rust 本轮未改动。
- 统一 Build 工作流覆盖四端构建、Android 固定签名指纹校验与发布附件校验。

## 尚未完成的验收

Windows 真机关闭按钮响应、Alt+F4、有/无活动会话、取消与布局保存仍需验收。Windows 输入与自动更新、Apple 生物识别、iPad 多窗口、Android 生物识别/应用内安装、双设备 GitHub 同步、弱网与长期日用仍未执行。
