# Irisonic Desktop (Windows x64)

基于 **Flutter Desktop（Windows x64）** 的原生桌面音乐客户端，遵循 macOS 26 (Tahoe) Apple Music Liquid Glass 视觉与交互规范，并完整兼容 Android 端音源 SDK、直连目录、`.lxmc` 备份与 LX Sync v4 协议。

## 核心技术栈

- **UI 与渲染**：Flutter `3.50.1` / Dart `3.14.0`（零代码生成、纯 Flutter 状态原语）、Liquid Glass 光学材质、GLSL 片元着色器（`assets/shaders/cover_fluid.frag`）、逐字扫光歌词与 AMLL 物理滚动
- **音频引擎**：`media_kit` + `libmpv` + Windows 共享 WASAPI、`lavfi` 10 段均衡器/空间增强/软限幅、双槽等功率 Crossfade（含连续专辑豁免）
- **JS 运行时**：`QuickJS-NG v0.11.0` 自有 C ABI 动态库（`windows/runner/quickjs/` → `irisonic_qjs.dll`），分别隔离 Trusted SDK 与 Untrusted 用户自定义音源
- **存储与同步**：`sqlite3` Native Asset（独立 DB Isolate、显式 SQL 与 WAL）、Windows DPAPI 凭据加密、`.lxmc`/JSON 编解码、LX Sync v4（HTTP + WebSocket）
- **Windows 系统集成**：`window_manager`、`flutter_acrylic`（DWM Mica/Acrylic/圆角）、`desktop_multi_window`（MiniPlayer 与 Win32 鼠标穿透桌面歌词）、`smtc_windows`、系统托盘与全局热键

## 目录结构

```text
apps/desktop/
├── pubspec.yaml                      # 依赖清单（D1b 经审批后锁定完整原生/网络/存储依赖）
├── analysis_options.yaml             # flutter_lints 静态分析配置
├── assets/
│   ├── sdk/                          # music-sdk-bundle.js & user-api-preload.js
│   ├── shaders/                      # cover_fluid.frag
│   ├── tray/                         # 托盘图标资源（irisonic.ico 等）
│   └── brand/                        # 品牌图形资源
├── lib/
│   ├── main.dart                     # 进程入口与引擎角色路由
│   ├── app/                          # bootstrap.dart, primary_app.dart, secondary_app.dart
│   ├── core/                         # model, async, theme, glass, shaders, audio, sdk (+ catalog), storage, sync, window
│   └── features/                     # shell, discover, charts, search, detail, library, player, lyrics, audio_fx, mini_player, desktop_lyrics, settings
├── test/                             # 单元与组件测试（<= 500 行/文件）
└── windows/
    ├── CMakeLists.txt
    ├── runner/                       # Win32 宿主工程、窗口命中测试与单实例互斥
    │   └── quickjs/                  # QuickJS-NG C ABI 桥接层
    └── third_party/                  # QuickJS-NG 源码锁定、补丁与开源许可声明
```

## 工具链要求

| 组件 | 版本 / 要求 | 用途 |
| :--- | :--- | :--- |
| **OS** | Windows 11 x64（兼容 Windows 10 21H2+） | 目标运行与打包平台 |
| **Flutter / Dart** | Flutter `3.50.1` / Dart `3.14.0`（MSVC 工具链） | 应用编译、测试与 Windows 桌面构建 |
| **Visual Studio** | Visual Studio 2022（Desktop development with C++）+ Windows SDK | CMake / Win32 Runner 与 `irisonic_qjs.dll` 编译 |
| **Node.js** | Node.js LTS（仅构建期使用） | 打包 `../../shared/music-sdk/` 至 `assets/sdk/music-sdk-bundle.js` |
| **Rust (MSVC)** | Rust `*-pc-windows-msvc` 工具链（D1b 构建期锁定） | 编译 `smtc_windows` 原生插件 |

## 常用开发与构建命令

在仓库根目录打包共享音源 SDK（务必指定 `--out`，避免覆盖 Android 目录）：

```powershell
node shared/music-sdk/build.mjs --out apps/desktop/assets/sdk/music-sdk-bundle.js
```

在 `apps/desktop` 目录下执行依赖解析、静态检查、测试与 Windows 构建：

```powershell
flutter pub get
flutter analyze
flutter test
flutter test integration_test/native_probe_test.dart -d windows
flutter build windows --debug
flutter build windows --release
```

## 相关规范与共享模块

- 桌面端终版工程规范与实施蓝图：[DESKTOP_APPLE_MUSIC_SPEC.md](../../docs/DESKTOP_APPLE_MUSIC_SPEC.md)
- 跨端 Liquid Glass 视觉标杆：[IOS26_APPLE_MUSIC_SPEC.md](../../docs/IOS26_APPLE_MUSIC_SPEC.md)
- 跨端共享音源 SDK 与打包脚本：[shared/music-sdk/](../../shared/music-sdk/)
