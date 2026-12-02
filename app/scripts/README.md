# 构建说明

当前机器使用上级 `work/` 中的 Flutter 3.47.7、Dart 3.13.5、JDK 21、Android SDK 35/36、Build Tools 36.0.0、NDK 28.2.13676358、Android CMake 3.22.1 和 Visual Studio 2022 C++ 工具链。`dev.ps1` 使用 P: 目录别名，避免路径空格影响原生构建。

本机 Gradle 缓存配置使用项目专用的 127.0.0.1:18884 下载缓存，依赖来自原始发布者仓库。`dev.ps1 -Action android` 在需要时自动启动此缓存服务；它不属于应用运行依赖，发布包无需开发工具或联网。

复制源码到另一台机器时，安装 Flutter 与对应平台工具链后可直接使用标准命令：

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release --target lib/main.dart
```

Android：创建自己的签名密钥，在 `android/key.properties` 中配置 `storeFile`、`storePassword`、`keyAlias`、`keyPassword` 后运行 `flutter build apk --release --target lib/main.dart`。当前设备的私人签名密钥在上级 `work/signing/`，不包含在源码包内。已有用户更新必须继续使用原密钥。

`lib/smoke_main.dart` 与 `test_support/native_probe.dart` 是隔离数据目录下的原生验证入口。生产构建始终使用 `lib/main.dart`。`package-release.py` 仅归档现有产物，运行前须确认它们来自生产入口。

`test_support/desktop_integration_probe.dart` 配合 `verify-desktop-integration.py <probe.exe> <空结果目录>` 验证真实 Windows 自启动注册、物理程序路径、隐藏启动、托盘恢复和退出。脚本会暂时改写当前用户的 FocusGarden 自启动项，并在 finally 中恢复原值；不操作已有应用窗口或个人数据库。验证完成后必须重新构建生产入口，再打包。

`test_support/workflow_probe.dart` 配合 `verify-workflow.py <probe.exe> <空结果目录>` 验证 Windows 原生置顶、任务提示音、完成置底、删除保存及托盘退出。1.3.0 增加实际短计时验证：第四次完成自动长休息、休息结束等待手动开始、两种到点提示音，确认只保存专注记录。全程使用独立数据库。`package-release.py` 将桌面产物放在 `releases/FocusGarden-<版本>-Windows-x64/FocusGarden-Windows-x64/`，避免覆盖仍在运行的旧版文件。

1.3.1 的原生验证还会打开任务详情、勾选子任务、检查音效错误、请求滚动至日期并验证名称位置，最后点击保存并核对结果。截图与结果写入指定空结果目录，不使用个人数据库。

1.6.0 新增 `test_support/settings_probe.dart`，配合 `verify-custom-shortcuts.py <probe.exe> <空结果目录>` 验证真实全局快捷键触发、音乐 / 计时分离、占用时回滚、变更后释放旧组合键，以及本机设置持久化。仅在显式指定隔离环境时运行，不使用正式数据或修改开始菜单。测试组合键为 Ctrl+Shift/Alt+F9、F10，占用测试仅在验证进程中注册并释放。测试入口构建后必须重新构建 `lib/main.dart`，再生成正式发布包。

1.7.0 的 `test_support/note_file_probe.dart` 配合 `verify-note-file.py <probe.exe> <空结果目录>`，验证 Windows 通过系统文件关联打开包含中文、空格及符号的本地文件，链接改名不改变目标，并拒绝缺失文件、网页和非本地路径。脚本为 UUID 命名的专用扩展名临时创建当前用户关联，由隔离的接收程序回写结果，不启动用户现有文档程序；finally 删除本次创建的注册表项。只有显式隔离环境才允许运行，不使用个人任务数据库。完成后必须重新构建生产入口再打包。

1.8.0 新增 `test_support/playlist_probe.dart` 与 `verify-playlists.py <probe.exe> <空结果目录>`。脚本生成三个 WAV 样本，在独立数据库、零音量下验证自动切歌、列表循环、随机模式点歌映射、切换后替换队列、空歌单清空队列、专注暂停 / 继续联动、歌曲移动复制及重启恢复。不会读取用户音乐或个人记录；测试入口仅在显式隔离环境中运行。完成后重新构建 `lib/main.dart`，再打包正式发布。

1.10.0 的歌单验证增加已成功注册的 Ctrl+Shift+右 / 左方向键真实输入，检查前 / 后一首分发、连续两次列表循环、单曲循环和暂停时切歌。脚本仅在隔离测试进程确认占有这两个组合键后发送键盘输入；未注册成功则停止，不对其他应用发送未确认的组合键。

1.13.0 将采集脚本作为资源交付。安装 Python 的 `requests` 后，运行 `python app/assets/study_scraper.py --selftest` 验证解析，运行 `python app/test_support/test_scraper_security.py` 验证 Cookie 域名、HTTPS、跨站跳转阻断及平台内正常跳转；这两项均不联网、不读取真实 Cookie。Windows 工作流也执行这两项检查。`flutter test` 中的 Python 进程测试使用临时目录和虚构采集输出，验证启动、取消及网络等待不阻塞专注控制。

1.14.0 新增 `python app/test_support/test_scraper_expiry.py`，使用固定日期验证 7 / 30 天、闰月边界、完成状态、忽略计数及命令行参数，测试不联网。`flutter test` 验证同一套导入过滤及截止日期自动进入时间选择、全天、取消和窄屏布局。

1.14.4 的 Windows 毛玻璃探针需要可交互的桌面和带 Tkinter 的 Python 环境。在 `app` 目录运行以下命令，将结果写入空目录。探针在置顶窗口下方交替显示宽、窄条纹，分别测量两种图案的对比度变化，以验证背景模糊。它还检查透明度调节、前景数字可见性以及普通窗口和最大化窗口的还原。结果目录会包含测量数据和使用测试图案生成的预览图。最后一条命令重新构建正式入口，供后续打包。

```powershell
flutter build windows --release --target test_support/pinned_window_probe.dart
python -m pip install Pillow pywin32
python scripts/verify-pinned-window.py build/windows/x64/runner/Release/focus_garden.exe ../work/frosted-window-check
flutter build windows --release --target lib/main.dart
```

1.15.0 的 `test_support/morning_open_probe.dart` 使用真实 Windows 窗口和独立 SQLite 文件验证「今日开始」的首次展示。构建该入口后设置 `FOCUS_NATIVE_PROBE=1`，将 `FOCUS_MORNING_PROBE_DIR` 指向一个新的空目录。依次以 `FOCUS_MORNING_PROBE_MODE` 为 `tray`、`reopen`、`cold` 各运行一次同一程序，仅第一次传入 `--autostart`。三次共用该测试目录，分别检查隐藏自启后首次显示、同日重启和次日冷启动。每次生成同名 JSON 结果。验证结束后重新构建 `lib/main.dart`。
