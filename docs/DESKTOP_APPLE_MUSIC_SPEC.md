# Irisonic Desktop (Windows x64 — Flutter Desktop) 终版工程规范与实施蓝图（SSoT）

> **文档定位**：本文档为 **Irisonic Desktop（Windows x64 — Flutter Desktop）** 的唯一真实数据源（Single Source of Truth, SSoT），融合视觉交互体系与核心工程契约，消除路径、材质与运行时的历史分歧。
> **设计标杆**：**macOS 26 (Tahoe) Apple Music** Liquid Glass 体系（对齐仓库 [IOS26_APPLE_MUSIC_SPEC.md](./IOS26_APPLE_MUSIC_SPEC.md) 与 Android 原生 Shader/歌词沉淀），同时严格兼容 Android 端音源 SDK、直连目录、`.lxmc` 备份与 **LX Sync v4** 线协议。

---

## 一、全局约束、工具链与评审红线

### 1.1 目标环境与固定工具链
- **运行平台**：Windows 11 x64 为首发发布目标（兼容 Windows 10 21H2+），Flutter Desktop（Skia / Impeller 兼容）。
- **构建工具链**：Visual Studio 2022（Desktop development with C++）+ Windows SDK；Flutter `3.50.1`（Windows 归档 SHA-256：`33c1e3d4dd08f1136ddb9c7976cfd2b0ab20296f1565b78ba176a4cbb4e140eb`）；Dart `3.14.0`（`sdk: ^3.14.0`）；Node.js（仅用于构建期打包 `shared/music-sdk`）；Rust MSVC 工具链（于 D1b 洁净构建时锁定具体版本以编译 `smtc_windows`，并记录所有随包分发原生二进制的 SHA-256 与开源许可声明）。

### 1.2 A3 工程模块化与零代码生成约束
- **文件与函数规模**：所有 `.dart` 生产与测试文件原则 **`<= 500` 行**（硬红线 `800` 行）；单函数或 Widget `build()` **`<= 80` 行**（硬红线 `120` 行）。UI 渲染层与状态归约、音频引擎、Win32 FFI 严格隔离。子任务拆单每单改动 **`<= 5` 文件**、净改动 **`~300` 行**。
- **零代码生成（Zero Codegen）**：禁止引入 `build_runner`、`freezed`、`json_serializable`、`riverpod_generator` 或 `drift`。模型使用手写不可变 Dart 类/Record，状态使用 `ValueNotifier<T>` / `ChangeNotifier` / `InheritedWidget`，持久层使用显式 SQL。
- **并发与所有权不变量**：所有状态变更按单一 Owner 串行化；所有外部异步调用必须携带 `CancelToken` 与单调递增 `generation` / `requestId`；持久化状态仅在事务提交（Commit）后对外发布；未知或过期回调不得完成或回滚更新一代操作。
- **协议兼容 vs Windows 策略边界**：Parity 测试前必须冻结 Android 与 `shared/music-sdk` 参考提交及源码哈希，以 `entry.js`、`request.js`、`user-api-preload.js` 为夹具基准（Oracle）。Wire 字段名、结构、支持类型与 Android 完全一致；桌面策略差异显式锁定如下：

| 维度 | Android 参考策略 | Irisonic Desktop（Windows x64）明确策略 |
| :--- | :--- | :--- |
| **输出设备路由** | Android 音频焦点与系统路由 | 共享 WASAPI（`audio-exclusive=no`），持久化用户设备 ID 并支持热插拔自动回退 `auto` |
| **DSP / 音效链** | `DynamicsProcessing` / 浮点软 DSP | `libmpv` `lavfi` PEQ 近似（10 段）+ `extrastereo`/`crossfeed` + `alimiter` 峰值控制，无 bit-perfect 宣称 |
| **曲目过渡** | 单播放器淡出/切歌/淡入 | 双槽真叠加等功率 Crossfade（`cos/sin`）+ **`ORDER` 连续同专辑豁免**（走 `gapless-audio=weak`） |
| **本地文件路径** | Android SAF URI / 私有路径 | Win32 本地路径校验 + `explorer /select,"<path>"`；导入的 Android `filePath` 保留 wire 原值并提示重连 |
| **HTTP 与资源上限** | OkHttp 共享客户端 + 移动内存预算 | 三路隔离 Dio（SDK 64/16、Script 32/8、Sync 独立），JS 流式响应上限 `4 MiB`，解压备份 `32 MiB` / 同步帧 `16 MiB` |
| **凭据安全存储** | Android Keystore / EncryptedPrefs | Windows **DPAPI**（当前用户作用域）加密，绑定规范化 `baseUrl + /id`；凭据严禁入库 `settings` JSON 或日志 |

### 1.3 五大核心审查场景（Release Mandatory Review Focus）
1. **脚本切换竞态（D2）**：旧脚本的迟到 HTTP 响应或定时器触发时，仅原会话可消费，卸载（teardown）时一次性终止并清理所有在途请求。
2. **过渡期设备丢失（D3）**：Crossfade 期间拔出或失效目标音频设备，按权威曲目与进度单次恢复，严禁队列重复跳歌。
3. **跨源同名实体消歧（D2）**：不同音源返回同名或同合成 ID 专辑时，严格保留源限定身份（source-qualified ID）与稳定聚合顺序。
4. **损坏备份 / 同步并发事务（D4）**：本地编辑期间收到损坏 gzip 或远端同步帧时，导入与同步事务要么原子提交，要么完整保留前一修订版本。
5. **桌面歌词恢复性（D5）**：锁定态鼠标穿透桌面歌词经历显示器/DPI 变更或子引擎重启后，仍可通过主窗口或系统托盘恢复并重新订阅权威播放态。

---

## 二、统一工程目录与核心架构契约

### 2.1 `apps/desktop` 统一目录树（唯一路径真源）

```text
apps/desktop/
├── pubspec.yaml                            # D1b 经 A1 审批后启用完整外部依赖锁定
├── assets/
│   ├── sdk/
│   │   ├── music-sdk-bundle.js             # 由 shared/music-sdk/build.mjs 构建生成
│   │   └── user-api-preload.js             # 复制自 Android user-api-preload.js（记录 SHA-256）
│   ├── shaders/
│   │   └── cover_fluid.frag                # Android AGSL 精确移植的 Flutter GLSL 片元着色器
│   ├── tray/                               # irisonic.ico 及托盘状态图标
│   └── brand/                              # 品牌矢量/图标资源
├── lib/
│   ├── main.dart                           # 入口分发与引擎角色（primary / miniPlayer / desktopLyrics）
│   ├── app/
│   │   ├── bootstrap.dart                  # 仅 primary 初始化权威端口并管理反序释放
│   │   ├── primary_app.dart                # 主窗口路由树与主题注入
│   │   └── secondary_app.dart              # MiniPlayer / 桌面歌词子引擎入口（只读投影+命令转发）
│   ├── core/
│   │   ├── model/                          # MusicInfo, MusicMeta, QualityItem, LyricData, CatalogModels
│   │   ├── async/                          # CancelToken, Deadline, SerialExecutor
│   │   ├── theme/                          # liquid_colors, liquid_typography, liquid_motion, concentric_radius, irisonic_theme
│   │   ├── glass/                          # liquid_glass_surface, liquid_popover, scroll_edge_effect, liquid_buttons
│   │   ├── shaders/                        # cover_fluid_background, cover_fluid_texture, fluid_mesh_fallback
│   │   ├── audio/                          # audio_port, playback_coordinator, queue_reducer, track_url_resolver,
│   │   │                                   # mpv_backend, output_router, eq_model, eq_graph, crossfade_policy, media_cache, lyric_clock
│   │   ├── sdk/                            # catalog_port, sdk_bridge, user_api_bridge, script_host, host_http, host_crypto
│   │   │   └── catalog/                    # online_catalog_client, provider_codecs, catalog_aggregator, catalog_cache
│   │   ├── storage/                        # database_worker, migrations, repositories, downloads, library_tx, settings_store
│   │   ├── sync/                           # backup_codec, track_wire_codec, lx_sync_wire, lx_sync_auth, lx_sync_session, lx_sync_reducer
│   │   └── window/                         # window_roles, window_bridge, media_controls, hotkeys, tray, placement,
│   │                                       # win32_window_effects, win32_click_through, explorer_reveal
│   └── features/
│       ├── shell/                          # desktop_shell, frameless_titlebar, glass_sidebar, floating_playback_bar, docked_side_panel
│       ├── discover/                       # home_page, editorial_shelf, quick_continue_strip
│       ├── charts/                         # new_charts_page, top_charts_grid, genre_tiles
│       ├── search/                         # search_page, search_results_view, top_result_card
│       ├── detail/                         # playlist_detail_page, album_detail_page, artist_detail_page, detail_hero_header, track_table_row
│       ├── library/                        # pins_grid_page, albums_grid_page, artists_split_page, songs_table_page, downloaded_page
│       ├── player/                         # immersive_player_overlay, player_cover_column, player_corner_chrome, player_queue_pane
│       ├── lyrics/                         # lyrics_viewport, lyric_row, timed_lyric_text, lyric_sweep_painter, interlude_dots, translate_popover
│       ├── audio_fx/                       # equalizer_popover, eq_sliders_curve, sound_enhancer_section, eq_presets
│       ├── mini_player/                    # mini_player_app, mini_expanded_view, mini_artwork_view, mini_compact_strip
│       ├── desktop_lyrics/                 # desktop_lyrics_app, desktop_lyrics_toolbar, desktop_lyrics_renderer
│       └── settings/                       # settings_modal, settings_playback_tab, settings_appearance_tab, shortcuts_controller
└── windows/
    ├── runner/                             # CMakeLists, Win32 窗口命中测试/几何/单实例互斥、DWM 适配
    │   └── quickjs/                        # ir_qjs.h / ir_qjs.c（irisonic_qjs.dll 项目自有 C ABI）
    └── third_party/                        # QuickJS-NG v0.11.0 源码锁定、补丁与 LICENSE 声明
```

### 2.2 状态所有权与核心端口接口
- **单向依赖**：`features/* → core/* ports → injected adapters`。SQLite Worker 与两套 QuickJS 运行时（Trusted SDK / Untrusted User API）各驻留独立 Isolate；次级窗口引擎严禁实例化音频、数据库或 JS 引擎。
- **身份双轨制**：`PlaybackCoordinator` 唯一持有播放队列与每条播放实例的桌面独立 `entryId`（允许同曲多次入队），播放进度在持久层与 IPC 全程以**整型毫秒（`int positionMs`）**传递；`LibraryRepository` 唯一执行持久库变更；备份与 LX Sync 仅使用规范协议 ID。
- **窄投影与时钟外推**：播放游标（playhead）与队列/元数据/歌词快照拆离暴露；UI 在两次快照间以本地单调时钟外推。

```dart
typedef JsonObject = Map<String, Object?>;

abstract interface class CatalogPort {
  Future<Object?> dispatch(String method, JsonObject args, CancelToken cancel);
}

abstract interface class UserSourcePort {
  ValueListenable<UserSourceStatus> get status;
  Future<void> activate(UserScript script);
  Future<void> unload();
  Future<bool> awaitInitialized(Duration timeout, CancelToken cancel);
  bool supportsAction(String source, String action);
  Future<String> getMusicUrl(MusicInfo track, String quality, CancelToken cancel);
  Future<LyricData?> getLyricOverride(MusicInfo track, CancelToken cancel);
  Future<String?> getPicOverride(MusicInfo track, CancelToken cancel);
}

abstract interface class AudioPort {
  Stream<AudioEvent> get events;
  Future<void> open(ResolvedAudio media, {required int generation, required bool play});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double percent);
  Future<List<OutputDevice>> listOutputs();
  Future<void> switchOutput(String deviceId);
  Future<void> dispose();
}

abstract interface class PlaybackCommands {
  ValueListenable<PlaybackSnapshot> get snapshot;
  Future<CommandAck> dispatch(PlaybackCommand command);
}
```

---

## 三、视觉令牌、Liquid Glass 材质与 Tahoe 桌面壳体

### 3.1 语义色阶（Light / Dark Base / Dark Elevated）

| 语义 Token | Light | Dark (Base) | Dark (Elevated — 浮层/MiniPlayer) | 用途 |
| :--- | :--- | :--- | :--- | :--- |
| `canvasBackground` | `#FFFFFF` | `#1C1C1E`（主内容） / `#000000`（沉浸） | `#242426` | 主画布与沉浸底色 |
| `secondarySurface` | `#F5F5F7` | `#232325` | `#2C2C2E` | 卡片底板、次级容器 |
| `tertiarySurface` | `#FFFFFF` | `#2C2C2E` | `#3A3A3C` | 输入框、分段控件底槽 |
| `labelPrimary` | `#000000` | `#FFFFFF` | `#FFFFFF` | 主标题、曲名、活跃主歌词 |
| `labelSecondary` | `#3C3C43` @ 60% | `#EBEBF5` @ 60% | `#EBEBF5` @ 60% | 歌手、专辑、元信息 |
| `labelTertiary` | `#3C3C43` @ 30% | `#EBEBF5` @ 30% | `#EBEBF5` @ 30% | 占位符、快捷键提示 |
| `separator` | `#3C3C43` @ 16% | `#FFFFFF` @ 12% | `#FFFFFF` @ 14% | `0.5dp` 细分割线 |
| `accent`（品牌主红） | `#FA2D48` | `#FF375F` | `#FF375F` | 唯一主 CTA 与激活态 |
| `glassTintRegular` | `#FFFFFF` @ 68% | `#262629` @ 68% | `#2E2E32` @ 74% | 侧栏、播控栏、弹窗、停靠抽屉 |
| `glassTintClear` | `#FFFFFF` @ 18% | `#FFFFFF` @ 14% | `#FFFFFF` @ 16% | 沉浸页与封面浮层（严禁与 `Regular` 混用） |

### 3.2 桌面排版与强制等宽数字（Tabular Figures）
字体回退链：`'SF Pro Display', 'SF Pro Text', 'Segoe UI Variable Display', 'PingFang SC', 'Microsoft YaHei UI'`。
**硬规则**：所有实时时间戳、播放进度、曲目时长、专辑轨道号、榜单排名、EQ 分贝值、下载体积/码率必须显式声明 `fontFeatures: [FontFeature.tabularFigures()]`（`tnum`）。

| 语义层级 | 字号 (`sp`) | 字重 | 行高 | 典型用途 |
| :--- | :---: | :--- | :---: | :--- |
| `displayHero` | `32` | Bold (`w700`) | `1.20` | 主页/新发现/资料库/详情页大标题 |
| `lyricDesktop` | `28–34` | ExtraBold (`w800`) | `1.22` | 沉浸双栏主歌词（字距 `-0.5`） |
| `lyricDocked` | `20–24` | Bold (`w700`) | `1.24` | 右侧停靠面板 / MiniPlayer 歌词 |
| `sectionTitle` | `20` | Bold (`w700`) | `1.25` | 货架分区标题（带 `›`） |
| `trackHeadline` | `15` | Semibold (`w600`) | `1.30` | 播放页歌名、弹窗标题 |
| `body` | `13.5` | Regular (`w400`) / Medium (`w500`) | `1.35` | 曲目主标题、侧栏主项、设置项 |
| `subhead` | `12.5` | Regular (`w400`) | `1.35` | 歌手、副标题、停靠态译文 |
| `caption` | `11.5` | Medium (`w500`) | `1.30` | 侧栏分组头、表头、时间戳 `tnum` |
| `micro` | `10` | Semibold (`w600`) | `1.20` | `无损` / `SQ` / `HR` / `E` 微胶囊 |

### 3.3 同心圆角、光学材质与四档弹簧
- **同心圆角公式**（所有嵌套容器强制调用，禁止硬编码差值）：
  ```dart
  double concentricRadius(double outerRadius, double padding, {double min = 6.0}) =>
      (outerRadius - padding).clamp(min, outerRadius);
  ```
- **双材质语义**：
  - `LiquidGlassVariant.regular`：`BackdropFilter(sigmaX: 20, sigmaY: 20)` + `ColorFilter.matrix`（饱和度 `1.25×`）+ `glassTintRegular` + **45° 菲涅尔高光描边**（左上 `white @ 0.42` 浅 / `0.22` 深 → 右下 `white @ 0.10`，线宽 `0.75dp`）+ 柔和外投影（`blurRadius: 24, offset: (0, 8), black @ 0.14` 浅 / `0.36` 深）。
  - `LiquidGlassVariant.clear`：仅用于沉浸角标胶囊、封面悬浮钮与 MiniPlayer 悬停工具栏；当背景亮部平均亮度 `> 0.65` 时自动叠加 `black @ 0.35` 护栏保障白字对比度。
- **`ScrollEdgeEffect`**：所有滚动内容区顶部（标题栏下）与底部（悬浮播控栏后）叠加 `24–36dp` 软渐隐边缘遮罩。

| 弹簧档位 | `SpringDescription` | 适用交互 |
| :--- | :--- | :--- |
| `SpringSnappy` | `mass: 1.0, stiffness: 520, damping: 35.6`（`ζ ≈ 0.78`） | 玻璃圆钮按压（`1.04×` 微抬提亮；大卡/行 `0.98×`）、Popover `0.88 → 1.0` 弹出 |
| `SpringGentle` | `mass: 1.0, stiffness: 320, damping: 30.8`（`ζ ≈ 0.86`） | 侧栏折叠、右侧停靠抽屉、沉浸页单栏↔双栏平移、页面转场 |
| `SpringBouncy` | `mass: 1.0, stiffness: 420, damping: 23.8`（`ζ ≈ 0.58`） | 封面暂停/播放 `0.86× ↔ 1.0×` 呼吸缩放、喜爱红心弹跳 |
| `SpringFluid` | `mass: 1.0, stiffness: 220, damping: 27.3`（`ζ ≈ 0.92`） | 歌词焦点切换、流光过渡、桌面歌词显隐 |

### 3.4 三区 Tahoe 壳体与三态沉浸播放页
- **自定义无边框标题栏（`height: 44dp`）**：`window_manager` 移除原生标题栏，保留原生阴影、Aero Snap 与 Win11 圆角（`DWMWCP_ROUND`）。左段为侧栏折叠钮与 `[ ‹ | › ]` 前进后退胶囊；中段为全透明 `DragToMoveArea`（双击最大化）与滚动渐显折叠标题；右段为透明悬浮态 `min / max / close`（`40×32dp` 圆角 `8dp`，关闭悬停 `#E81123` @ 85%）。
- **左侧 Liquid Glass 侧栏（`width: 228dp`，范围 `220–240dp`）**：支持 Win11 DWM Mica/Acrylic + `Regular` 叠层；窗口宽 `< 880dp` 自动收起为浮动抽屉。包含：① 主导航（`搜索`、`主页`、`新发现`）；② 可折叠/排序 `资料库`（`置顶 Pins` 最多 6 项 + `最近添加`/`艺人`/`专辑`/`歌曲`/`已下载`）；③ 可折叠 `播放列表`（`+` 新建歌单/文件夹、`全部歌单`、`喜爱歌曲`、树形文件夹与 `24×24dp` 封面歌单）；④ 底部锚定状态圆点、`桌面歌词`开关与 `设置`。
- **底部悬浮播控栏（Floating Playback Bar）**：居中悬浮于底边上方 `14dp`（内容在背后滚动透出），高 `62dp`、圆角 `20dp`、宽 `clamp(560dp, contentWidth - 48dp, 860dp)`（窄窗缩至 `460dp`）。
  - **左段（Transport）**：`随机`、`上一首`、`播放/暂停`（`34dp`）、`下一首`、`循环`（激活态品牌红 + 底部 `3dp` 圆点）。
  - **中段（Track Capsule）**：内嵌同心圆角 `12dp` 微暗槽，`44×44dp` 封面悬停显展开图标、渐隐跑马灯歌名、歌手跳转、喜爱/`···`、底缘 `3dp→6dp` 贴合进度条 + `tnum` 时间气泡。
  - **右段（Quick Actions）**：红胶囊歌词钮、队列钮、输出/EQ Popover 钮、`>= 1280dp` 展示 `76dp` 音量滑块（窄窗收为单图标 Popover，支持滚轮调节）。
- **右侧停靠面板（`width: 320–340dp`）**：`>= 1080dp` 推挤内容区三栏并行，`< 1080dp` 悬浮抽屉覆盖；顶部 `[ 歌词 | 队列 ]` 分段胶囊与展开全屏钮。
- **三态沉浸式播放页（共享组件树，不重建封面与歌词滚动位置）**：`Ctrl+Shift+F` 真全屏或点击封面展开覆盖，背景由 `cover_fluid.frag` 渲染。
  - **State 1（纯封面）**：居中方封面 `min(46vh, 440dp)`（圆角 `14dp`，`0.86× ↔ 1.0×` `SpringBouncy`）+ 歌名/歌手 + 无拇指进度条（`4→8dp`）+ 居中音质微胶囊（`无损`/`SQ`/`HR`/Crossfade 期间显示 `"Mixing"`）+ 5 键播控；鼠标静止 `2.5s` 后四角 `Clear` 控制胶囊平滑淡出。
  - **State 2（双栏歌词）**：左栏 `~42%`（`340–480dp`）保持封面/播控，右栏 `~58%` 展示大字逐字歌词。
  - **State 3（双栏队列）**：左栏静止对齐，右栏展示 `继续播放 (Up Next)`（`∞ 自动连播` + `淡入淡出` 双胶囊、上滑揭示 `播放历史 (History)`、拖拽重排、悬停 `×`、`Delete` 移除）。
  - **四角 `Clear` 胶囊（叠加 35% 亮底护栏）**：左上 `[ × | MiniPlayer ]`、右上 `[ 输出/EQ | 内联音量 ]`、右下独立圆钮 `[ A/文 ]`（翻译/发音/4 档字号，无译无音置灰）+ 分段胶囊 `[ 歌词 | 队列 ]`（再次点击已激活项回到 State 1）。

---

## 四、逐字歌词、Cover Fluid Shader 与性能护栏

### 4.1 锐利逐字扫光与 AMLL 物理滚动
- **核心视觉红线**：活跃行字形必须 **`blur = 0px` 刀锋锐利**，严禁对当前演唱行整行或未唱字施加模糊滤镜。
- **双层合成与扫光**：
  - 底层（未唱字）：`TextPainter` 绘制锐利半透明字形（暗色/沉浸背景 `white @ 0.40`；浅色停靠面板 `#6E6E73`）。
  - 前景（已唱/扫光字）：在 `Canvas.saveLayer` + `BlendMode.dstIn` 遮罩层内绘制 `#FFFFFF`（浅底 `#000000`）锐利字形与柔和外发光 `Shadow(white @ 0.28, blurRadius: 16)`。
  - 线性扫光遮罩：每词/音节进度 `fraction = ((positionMs - word.startMs) / word.durationMs).clamp(0, 1)`，过渡带宽 `fadeWidth = (0.4 * lineHeight).clamp(12.0, 20.0)`（RTL 文本自动反转）。
- **长音 Bloom、弹性微上浮与时钟外推**：
  - 长音节（持续 `>= 450ms`）额外叠加 `260ms` 正弦包络尾韵光晕（`sin(π * elapsed / window)`）。
  - 逐字拆分 `WordSweepSegment`（坐标直接取自完整行 `TextPainter.getBoxesForSelection` 保全字距与连字），起唱微浮 `translateY = -2.5dp * easeOutCubic(attack)` 后回落。
  - 播放态以 Flutter `Ticker` 驱动子帧时钟外推，上限 `LYRIC_CLOCK_MAX_LEAD_MS = 120ms`；暂停即停 `Ticker` 零功耗。
- **副行排版**：
  - 和声 / 对唱：`0.78×` 字号、`alpha 0.65` 紧贴主行下方或右对齐（双人合唱分列左右）。
  - 发音（Romaji）与翻译：`topGap: 3–4dp`，字号 `(baseFontSize * 0.58).clamp(12, 17)`，`FontWeight.w500`，颜色 `white @ 0.56`（活跃行保持 `0px` 模糊）。
  - Credits 制作人员行：沿用正则识别（`作词/作曲/编曲/混音/...` 及索引/长度阈值），降级为 `14sp Medium` 紧间距并关闭光晕。
- **非活跃行景深、桌面悬停清晰化与 AMLL 物理滚动**：
  - 距离衰减景深（仅作用于视口内可见项，超出 15 行直接 `Opacity`）：活跃 `0px`（`alpha 1.0`, `scale 1.025`）、`+1` `1.2px`（`0.38`）、`-1` `2.0px`（`0.26`）、距 2 行 `3.2px`（`0.22`）、`>= 3` 行封顶 **`5.0px`**（`0.16`），暂停态模糊乘 `0.65`。
  - 桌面悬停/浏览态：指针进入（`MouseRegion.onEnter`）或滚动后 **`180ms` 内所有可见行去模糊至 `0px`**（`alpha >= 0.52`）并渐显细圆角滚动条；悬停行现 `10dp` 微亮底片（`white @ 0.08`），单击即 Seek 并退出浏览态；无点击 `3.2s` 自动恢复跟唱与景深。
  - 间奏呼吸三点（`•••`）：前奏或句间空白 `>= 910ms` 插入占位行，3 圆点错峰 `80ms` 淡入、周期 `4000ms` 脉冲缩放（`1.0× → 1.25×`），下一句前 `300ms` 退场。
  - AMLL 物理滚动：`posY` 动态弹簧（`mass = 0.9`, `stiffness ∈ [170, 220]`, `damping = 2.2 * sqrt(stiffness)`）+ 视口瀑布交错延迟（首行 `50ms`，逐行 `/ 1.05` 衰减；Seek 或手动滚动时清零）。

### 4.2 Cover Fluid Shader（`assets/shaders/cover_fluid.frag`）
- **AGSL → Flutter GLSL 关键修正**：① Flutter `FragmentShader` 使用 `[0..1]` 归一化 UV 且采样器默认 `ClampToEdge`，故以三角波 `mirrorUv` 并收紧至 `[0.5/64, 63.5/64]`（`0.0078125 .. 0.9921875`）消除接缝；② 输出预乘 RGBA `vec4(col * a, a)`。
- **Uniform 布局锁定**：`float[0..1] = uResolution.xy`，`float[2] = uPhase`，`float[3] = uMixFactor`，`float[4] = uLyricScrim`，`float[5] = uAlpha`；`sampler[0] = uCoverCurrent`，`sampler[1] = uCoverPrevious`（无前图时绑定 `uCoverCurrent`）。

```glsl
#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uResolution;
uniform float uPhase;
uniform float uMixFactor;
uniform float uLyricScrim;
uniform float uAlpha;
uniform sampler2D uCoverCurrent;
uniform sampler2D uCoverPrevious;

out vec4 fragColor;

vec2 mirrorUv(vec2 uv) {
    vec2 t = mod(uv, 2.0);
    vec2 m = 1.0 - abs(t - 1.0);
    return clamp(m, vec2(0.0078125), vec2(0.9921875));
}

vec2 fluidUv(vec2 p, float angle, float zoom, vec2 drift, float warpAmp, float warpPhase) {
    float c = cos(angle);
    float s = sin(angle);
    vec2 q = vec2(p.x * c - p.y * s, p.x * s + p.y * c) * zoom;
    vec2 warp = vec2(sin(q.y * 3.1 + warpPhase), cos(q.x * 2.9 - warpPhase * 0.85)) * warpAmp;
    return mirrorUv(q + warp + 0.5 + drift);
}

vec3 blendFluidLayers(vec3 baseCol, vec3 midCol, vec3 hiCol, vec3 deepCol, vec2 p) {
    vec3 col = mix(baseCol, midCol, 0.48);
    float upperMask = smoothstep(-0.65, 0.45, -p.y) * 0.34 + 0.14;
    vec3 screenCol = 1.0 - (1.0 - col) * (1.0 - hiCol * 0.72);
    col = mix(col, screenCol, upperMask);
    float depthMask = smoothstep(-0.25, 0.68, p.y) * 0.34 + 0.12;
    return mix(col, deepCol * 0.78, depthMask);
}

vec3 gradeFluid(vec3 col, vec2 normUv, float scrim) {
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = clamp(mix(vec3(luma), col, 1.34), 0.0, 1.0);
    vec3 curve = clamp((col + 0.04) / 1.08, 0.0, 1.0);
    col = curve * curve * (3.0 - 2.0 * curve);
    float gradedLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    if (gradedLuma > 0.42) {
        float targetLuma = 0.42 + (gradedLuma - 0.42) * 0.40;
        col *= targetLuma / max(gradedLuma, 0.001);
    }
    vec2 centered = normUv - 0.5;
    float vignette = 1.0 - dot(centered, centered) * 0.36;
    float verticalShade = mix(0.92, 0.72, smoothstep(0.0, 1.0, normUv.y));
    col = col * vignette * verticalShade + vec3(0.020, 0.020, 0.028);
    float scrimFactor = mix(1.0, 0.72, clamp(scrim, 0.0, 1.0));
    return clamp(col * scrimFactor, 0.0, 1.0);
}

void main() {
    vec2 fragCoord = FlutterFragCoord().xy;
    vec2 safeRes = max(uResolution, vec2(1.0));
    vec2 normUv = fragCoord / safeRes;
    vec2 p = (fragCoord - safeRes * 0.5) / max(safeRes.x, safeRes.y);
    vec2 uv0 = fluidUv(p,  uPhase,              0.64, vec2(sin(uPhase), cos(uPhase)) * 0.09,                    0.055,  uPhase * 2.0);
    vec2 uv1 = fluidUv(p, -uPhase * 2.0 + 1.15, 0.76, vec2(cos(uPhase * 2.0), sin(uPhase)) * 0.11,              0.080, -uPhase * 3.0 + 1.7);
    vec2 uv2 = fluidUv(p,  uPhase * 3.0 + 2.35, 0.56, vec2(sin(uPhase * 2.0 + 1.0), -cos(uPhase * 2.0)) * 0.13, 0.065,  uPhase * 3.0 + 3.1);
    vec2 uv3 = fluidUv(p, -uPhase + 4.05,       0.86, vec2(-cos(uPhase), sin(uPhase * 2.0 + 0.8)) * 0.08,       0.045, -uPhase * 2.0 + 4.4);
    vec3 cur = blendFluidLayers(
        texture(uCoverCurrent, uv0).rgb, texture(uCoverCurrent, uv1).rgb,
        texture(uCoverCurrent, uv2).rgb, texture(uCoverCurrent, uv3).rgb, p);
    vec3 col = cur;
    if (uMixFactor < 0.999) {
        vec3 prev = blendFluidLayers(
            texture(uCoverPrevious, uv0).rgb, texture(uCoverPrevious, uv1).rgb,
            texture(uCoverPrevious, uv2).rgb, texture(uCoverPrevious, uv3).rgb, p);
        float t = clamp(uMixFactor, 0.0, 1.0);
        col = mix(prev, cur, t * t * (3.0 - 2.0 * t));
    }
    col = gradeFluid(col, normUv, uLyricScrim);
    float dither = fract(52.9829189 * fract(dot(fragCoord, vec2(0.06711056, 0.00583715)))) - 0.5;
    col = clamp(col + dither / 255.0, 0.0, 1.0);
    float a = clamp(uAlpha, 0.0, 1.0);
    fragColor = vec4(col * a, a);
}
```

- **纹理预处理与节流**：封面缩至 `96px`（5s 超时）→ 居中裁 `64×64` RGBA8888 → `Isolate.run` 执行 3-pass 分离镜像盒滤波（`radius = 5, passes = 3`）→ `ui.decodeImageFromPixels`。`Ticker` 严格 **30fps 节流**（`delta >= 33ms`，周期 `64,000ms`，初相 `0.7`），暂停/最小化/减弱动态效果时冻结；切歌 `900ms` 交叉淡变（首次 `650ms`）结束立即 `previousImage.dispose()`；异常无感降级 `FluidMeshFallbackPainter`。

### 4.3 渲染性能硬护栏
1. **单屏 `BackdropFilter` / `FragmentShader` 严格封顶 3 层**（主视图：侧栏/顶栏、悬浮播控栏、活跃 Popover/停靠面板；沉浸态：Shader 背景、`Clear` 胶囊合并层、活跃 Popover）；**严禁**在 `ListView` / `GridView` / `SliverList` 项或封面卡内使用 `BackdropFilter`；侧栏与 MiniPlayer 优先借助 Win11 DWM 原生合成。
2. **强制 `RepaintBoundary` 隔离清单**：`CoverFluidShaderCanvas`、`TimedLyricText`、`LyricsViewport`、`FloatingPlaybackBar`、`ActiveEqualizerBars`、`EqualizerCurvePainter`。
3. **资源与档位降级**：列表封面 `cacheWidth: 96`、网格 `360`、沉浸 `800`（`FilterQuality.medium`）；设置提供 3 档 Liquid Glass 渲染（`完整光学` / `均衡` / `低功耗静态磨砂`），`disableAnimations` 或软件渲染自动降级。核显（Intel UHD/Iris Xe）实测目标 **P95 `< 8ms @ 120Hz` / `< 12ms @ 60Hz`**。

---

## 五、双悬浮窗、全内容页面、音效浮层与快捷键

### 5.1 双独立悬浮窗口（`desktop_multi_window 0.3.1`）
- **MiniPlayer（`Ctrl+Shift+M`）**：`HWND_TOPMOST` 可切换 + `DWMWCP_ROUND` + `flutter_acrylic` Acrylic + `Regular` 45° 高光描边，记住显示器相对位置与三种形态：
  1. **展开歌词/队列（`~300×560dp`）**：顶栏 `56dp`（`40×40` 封面+歌名/歌手）悬停形变为 `[ ··· ] [ 歌词 | 队列 ] [ 音量 ]` 工具栏（附关闭/还原/置顶钮）；主体区渲染逐字歌词（带 `A/文` 浮层）或可重排队列；底栏 `64dp` 进度与播控。
  2. **全封面（`~300×360dp`）**：上方 `300×300dp` 全出血封面悬停浮现播控与模式切换胶囊；下方 `60dp` 磨砂歌名与进度条。
  3. **紧凑条（`~360×64dp`）**：`44×44` 封面 + 歌名/歌手，悬停右侧浮现 `⏮ ⏯ ⏭` 与展开钮，底缘 `2.5dp` 进度细线。
- **鼠标穿透桌面歌词（`Ctrl+Alt+U`）**：无边框置顶透明窗 `WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST`（不占任务栏与 `Alt+Tab`）。
  - **显示与自定义**：1–2 行（单行/双行交替/主词+译文），复用锐利扫光渲染器；可调字号（`20–48sp`）、字重、已唱/未唱/描边色（Apple 白/主题红/霓虹青/暖金预设 + 自定义）、对齐（左/中/右）。
  - **锁定与穿透**：未锁定态悬停浮现玻璃工具条（`⏮ ⏯ ⏭`、`🔒 锁定`、`字号 -/+`、`配色/对齐`、`单/双行`、`关闭`），支持拖拽与边缘吸附；锁定态通过 Win32 FFI `SetWindowLongPtrW(hwnd, GWL_EXSTYLE, exStyle | WS_EX_TRANSPARENT)` + `SetWindowPos` 开启跨进程真穿透（若透明 Flutter 合成或穿透在 D5 门禁失败，切为项目自有分层 Win32 简单歌词绘制器，保持同一 IPC 契约）；可通过极小解锁热区、系统托盘、主窗口按钮或全局热键解锁。

### 5.2 全内容页面、右键菜单、音效与设置

| 页面 | 布局结构与关键交互 |
| :--- | :--- |
| **主页 / Home** | 顶栏内置 **LX 多音源切换胶囊**；快速续播横向条；方形货架（`1:1`，`172dp`）与编辑精选货架（`3:4` / `16:10`，底部玻璃遮罩）；行左右悬停翻页圆钮 `< / >`，标题配 `›` |
| **新发现 / New** | 顶部宽幅 **Hero Banner 轮播**（底部 `Clear` 角标）；**3 列 × 4 行热门榜单网格**（带 `tnum` 排名与悬停播放罩）；流派/心情色彩瓷砖网格 |
| **搜索 / Search** | 顶部分段切换 **`在线音乐` / `资料库`**（含音源芯片）；空查询显示最近搜索与分类瓷砖；结果态左上 **Top Result** 大卡 + 右上 **4 首热门歌曲** + 下方横向分类货架 |
| **歌单详情** | 横向 Hero 头（`220dp` 封面 + 等宽双胶囊 `▶ 播放` 红 / `🔀 随机` + 收藏/下载/`···`）；实时搜索+过滤条；**严格使用 `44dp` 小封面 + 音柱叠盖（无序号）** |
| **专辑详情** | 同款 Hero 头 + 眉标（`流派 · 年份 · 无损`）；曲目表左侧为 **连续轨道号 `tnum` + 热门圆点 `•`**（**严禁每行重复渲染封面**），当前行以音柱平滑替代序号；底部发行信息与更多作品 |
| **艺人详情** | 全宽 Hero 横幅 + `▶ 播放` / `🔀 随机` / 收藏；多列热门曲（2–3 列 × 4 行）；唱片货架（`精选专辑` / `单曲与 EP` / `相关艺人`）+ 艺人简介 |
| **资料库（5 视图）** | ① **置顶**（≤ 6 项拖拽卡片）；② **最近添加 & 专辑**（4–6 列响应式网格）；③ **艺人**（`250dp` 左列表 + 右内联专辑曲目 Master-Detail）；④ **歌曲**（固定磨砂表头可排序表格，`Ctrl/Shift` 多选 + `Delete`）；⑤ **已下载**（`tnum` 体积/码率 + `explorer /select,"<path>"`） |

- **统一右键上下文菜单**：`Regular` 玻璃卡片（图标左对齐，顶附缩略头，分组 `≤ 3` 组，破坏性操作置底标红），覆盖 `下一首播放 / 加入队列 / 置顶 / 收藏到歌单 / 移至文件夹 / 换源 / 显示简介 (Ctrl+I) / 在资源管理器中显示 (Ctrl+Shift+R) / 删除`。
- **均衡器与音效浮层（`Ctrl+Alt+E`）**：总开关 + 输出设备下拉 + **`为此歌曲记住均衡器`（Per-Song EQ）** + 一键归零；22 组内置预设（`原声关闭`、`原声吉他`、`低音增强`、`低音减弱`、`古典`、`舞曲`、`深沉`、`电子 / EDM`、`平直`、`Hip-Hop`、`爵士`、`拉丁`、`响度`、`沙发音乐`、`钢琴`、`流行`、`R&B`、`摇滚`、`小扬声器`、`人声增强`、`影院环绕`、`深夜柔听`）+ 自定义预设；10 段 `31..16k Hz`（`±12dB`）竖向推子 + 实时贝塞尔曲线 + 软限幅灯；声音增强器 3 滑块（`Bass` / `Vocal` / `Spatial`，`0–100%`）。
- **设置弹窗（`Ctrl+,`，`760×540dp`）**：左分栏导航覆盖 `常规`、`播放与过渡`、`音效与输出`、`外观与歌词`、`音源与脚本管理`、`下载与缓存路径`、`快捷键一览`、`关于`。

| 快捷键 | 功能 | 快捷键 | 功能 |
| :--- | :--- | :--- | :--- |
| `Space` | 播放/暂停（输入框自动放行） | `Ctrl + I` | 曲目详情（标签/码率/路径） |
| `Ctrl + Shift + F` | 真全屏沉浸播放切换 | `Ctrl + Shift + R` | 在资源管理器中显示文件 |
| `Ctrl + Shift + M` | 悬浮 MiniPlayer 切换 | `Ctrl + ,` | 打开设置弹窗 |
| `Ctrl + Alt + U` | 停靠/桌面歌词显隐 | `Delete` | 从队列/歌单/下载移除（需确认） |
| `Ctrl + Alt + E` | 均衡器与音效浮层 | `Ctrl + Left / Right` | 上一首/下一首（`Shift` ±10s） |
| `Ctrl + L` | 定位滚动至当前播放曲目 | `Ctrl + Up / Down` / `M` | 音量 ±5% / 静音 |
| `Ctrl + F` | 聚焦搜索或页内过滤框 | `Alt + Left / Right` / `Esc` | 历史后退前进 / 关闭浮层与全屏 |

---

## 六、共享 SDK、QuickJS-NG 隔离与直连目录协议

### 6.1 Shared SDK 打包与桥接
- 从仓库根目录执行 `node shared/music-sdk/build.mjs --out apps/desktop/assets/sdk/music-sdk-bundle.js`（始终传 `--out` 避免写回 Android 目录）。若 `shared/music-sdk` 缺少 lockfile，D1b 需先锁定依赖并同步重编 Android 与 Desktop 包后再比对哈希。保留 polyfill 优先初始化、`es2020` IIFE 与 `RegExp.$1` 门控；Node 仅作构建工具。
- 复制 Android `user-api-preload.js` 至 `apps/desktop/assets/sdk/user-api-preload.js` 并记录 SHA-256。Trusted SDK 运行时注册宿主回调并加载包后，在生命周期初调一次 `init({})` 验证就绪，通过 `__sdk_dispatch(taskId, method, argsJson)` 调用并以 `__sdk_task_resolve` / `__sdk_task_reject` 按 `taskId` 回收，过滤过期完成项。

| Dispatch 方法与默认入参 | 返回结构 | 期限 |
| :--- | :--- | ---: |
| `init({})` | `{ok:true}` | 22 s |
| `searchMusic({source,keyword,page:1,limit:30})` | `{list,allPage,limit,total,source}` | 22 s |
| `searchSongList({source,keyword,page:1,limit:20})` | `{list,total,limit,source}` | 22 s |
| `searchTips({source,keyword})` / `hotSearch({source:'all'})` | 字符串数组（`kw` 回退）/ 解包热搜列表 | 8 s / 12 s |
| `getSongListSorts({source})` / `getSongListTags({source})` | `{id,name,tid?}[]` / `{hotTag,tags}` | 8 s / 22 s |
| `getSongList({source,sortId:'',tagId:'',page:1})` | `{list,total,page,limit,source}`（补写 source） | 22 s |
| `getSongListDetail({source,id,page:1})` | `{list,total,page,limit,source,info}` | 35 s |
| `getLeaderboards({source})` / `getLeaderboardDetail({source,bangid,page:1})` | `{list,source}`（`bangid` 字符串）/ 榜单详情 | 22 s / 35 s |
| `getLyric({musicInfo})` / `getPic({musicInfo})` / `getComments(...)` | 四轨歌词 / URL / `{source,comments,total,page,limit,maxPage}` | 15 s / 10 s / 15 s |
| `findMusic({musicInfo})` / `toOldMusicInfo({musicInfo})` | 规范曲目数组 / 旧版音源对象 | 20 s / 5 s |

- `all` 搜索与热搜按 `kw,kg,tx,wy,mg` 交错，单源上限 `min(limit, 20)` 按规范 `id` 去重，`allPage = nonempty ? page + 1 : page`；歌单聚合每源取 10 条，热搜去重限 30 条。`toOldMusicInfo` 对全数字 `tx.songId`、`tx.albumId`、`wy.albumId` 在可表示范围内转为有符号 64 位整数，静态存储保持字符串 ID。

### 6.2 独立直连目录（`core/sdk/catalog/` → `OnlineCatalogClient`）
- 拥有 `discoverSpotlight(source)`、`searchAlbums(source, q, page, limit)`、`searchArtists(source, q, page, limit)`、`albumDetail(seed)`、`artistDetail(seed)`，按 Android `CatalogModels.kt` 解析与回归比对。
- **聚合顺序**为 `wy,tx,kw,kg,mg`，按 `source + id` 去重、`total` 封顶 `Int.MAX_VALUE`、`hasMore = any`。单源预算 `12s`、聚合单源 `6s`（含 SDK 回退）、直连单请求 `4s`（用户取消独立于单源回退）。首屏直连空结果可回退 SDK 衍生结果，明确末页返回空。保留 `name:<lowercase>` 合成 ID（不作远端 ID 发送），优先匹配已知专辑 ID。非空 Spotlight 缓存 `15m`（每区 18 行），详情缓存 `30m`，按 Key 合并并发加载与写缓存。

| 音源 | 直连请求契约 | Spotlight 回退榜单 ID |
| :--- | :--- | :--- |
| `wy` | `/api/cloudsearch/pc` POST form（`10` 专辑 / `100` 艺人）、`/api/v1/album/{id}`、`/api/v1/artist/{id}`、`/api/artist/albums/{id}` | `3779629` |
| `tx` | `/cgi-bin/musicu.fcg` POST（`comm:{ct:24,cv:0,uin:0}`，搜索 `2` 专辑 / `9` 艺人，严格保留 MID 优先与键名大小写） | `27` |
| `kw` | `/r.s` GET（零基 `pn`，`ft=album/artist` 或 `stype=albuminfo/artist2music/albumlist`，兼容单引号载荷） | `17` |
| `kg` | `/api/v3/search/album`、`/api/v3/search/singer` 及成对详情/歌曲/专辑 GET | `31308` |
| `mg` | `search_all.do`（`searchSwitch` JSON + `channel:0146921`）、资源与内容接口 | `27553319`，再回退 SDK 搜 `新歌` |

### 6.3 曲目模型与 URL/歌词/封面解析器（`TrackUrlResolver`）
- **规范曲目结构**：顶层含 `id, name, singer, source, interval, meta`；`meta` 按 Android 声明顺序含 `songId, albumName, picUrl, qualitys, _qualitys, albumId, hash, strMediaMid, albumMid, id, copyrightId, lrcUrl, mrcUrl, trcUrl, filePath, ext`；`QualityItem` 键为 `type, size, hash`（默认空串、`source='wy'`、`type='128k'`，可空字段为 `null`）。桌面在模型外单独维护 `albumIdentity`、实测解码采样格式与队列上下文。
- **URL 解析优先级与降级阶梯**：
  1. 校验本地 `meta.filePath`（导入的 Android 本地路径保留在 `wire_json` 中，桌面不可用时提示重连）。
  2. 检查有效已完成下载（未触发刷新且未跳过本地下载）。
  3. 最长等待 `5s` 激活源脚本初始化。
  4. 按首选音质（默认 `flac`）沿 `flac24bit → flac → 320k → 128k` 仅向下取交集匹配（若曲目未声明音质键则允许 `128k`），每源最多 2 个候选、探测缓存后请求：
     - **主源**：总预算 `22s`、单候选 `14s`（超时即止）；命中终止词（`所有音源均失败`、`不支持`、`未启用`、`无法获取`、`版权`、`付费`、`不存在`、`无可用`）立即结束该源。
     - **跨源回退**：启用时总预算 `36s`，SDK 同名搜索 `12s` 合并最多 20 条缓存结果，最多尝试 3 个备选源（单候选 `12s`），回退结果写回原曲目别名缓存并保留真实候选身份供徽章展示。
  - 有效 HTTP(S) 结果缓存 `20 min`（Key 绑定 `activeScriptId + contentHash`，刷新或传输失败时清理相关缓存并跳过本地下载；已取消请求严禁写缓存）。
- **歌词与封面解析**：
  - 歌词优先级：`桌面自定义覆盖 > 有效缓存 > 脚本覆盖与 SDK > 前 2 首备选曲目`，正结果缓存 `14 天`，保留 `lyric/tlyric/rlyric/lxlyric` 四轨渐进解析与 Seek 定位行为。
  - 封面优先级：`有效 track 封面 > 缓存 > 脚本覆盖与 SDK > 首个匹配备选`（单次查找 `6s` 超时，正结果缓存 `30 天`），过滤 QQ 占位图 `M000null.jpg`、`M000.jpg`、`/null`。

### 6.4 QuickJS-NG C ABI 与传输隔离
- **选中方案**：钉死源码 `quickjs-ng v0.11.0`（commit `6a9fe9af5ca0bf7c49ae697edef44864272317d1`）于 `windows/third_party/`，静态链接 `qjs` 至 `irisonic_qjs.dll`，暴露项目自有 C ABI（`windows/runner/quickjs/ir_qjs.h`）：

```c
IrQjs* ir_qjs_create(const IrQjsConfig* config, IrHostCallback host, void* host_data);
int    ir_qjs_eval(IrQjs* vm, IrSlice source, IrSlice name, IrBuffer* result);
int    ir_qjs_call(IrQjs* vm, IrSlice global_name, IrSlice args_json, IrBuffer* result);
int    ir_qjs_pump(IrQjs* vm, uint32_t max_jobs, IrBuffer* error); // 0=drained, 1=more, <0=err
void   ir_qjs_destroy(IrQjs* vm);
void   ir_qjs_free(IrBuffer buffer);
```

- **单运行时配额与沙箱**：`64 MiB` 堆、`1 MiB` JS 栈、`500 ms` 单次求值/微任务链 CPU 上限、活跃 HTTP 与定时器各上限 `128`。严禁注入 QuickJS `std`/`os`/文件/网络/动态加载器。所有 FFI 调用由各自 Owner Isolate 串行进入，通过 `JS_ExecutePendingJob` 有界排干微任务。
- **Trusted SDK 绑定**：
  - HTTP：`__sdk_http(reqId, optionsJson)`、`__sdk_http_cancel(reqId)`；成功/HTTP 错误走 `__sdk_http_resolve(reqId, json)`（含最终 `url`、`2xx` 为 `ok:true`、小写头以 `; ` 拼接、二进制无换行 base64 或去 NUL UTF-8 文本），传输异常走 `__sdk_http_reject`。遵循 OkHttp 最多 20 跳重定向（禁止 HTTPS 降级），总预算 `20s`（非 `15s` 正值覆写为 `min(v, 20s)`，连接 `5s`、读写 `15s`）。
  - 定时器与加解密：`__sdk_set_timeout(id, ms)` / `__sdk_clear_timeout(id)` / `__sdk_timer_fire(id)`；`__sdk_md5/sha1/btoa/atob` 及 PointyCastle AES/RSA（**精确保留 Android `ECB_128_NoPadding` 实为 ECB+PKCS 填充的历史行为**，仅显式 `/NoPadding` 不填充，CBC IV 截断/补零至 16 字节，加解密失败返回 `""`）。
- **Custom LX User API 绑定**：
  - 独立上下文加载未修改 `user-api-preload.js`，前置绑定后调用 `lx_setup(sessionKey, id, name, description, version, author, homepage, rawScript)`。解析前 `4,096` UTF-16 字符注解，默认名 `自定义音源`、`1.0.0`，ID 为 `user_api_` + `md5(name + ':' + rawScript.take(256))` 前 12 位 hex；默认禁用，开启需显式风险提示。
  - 保留 `lx.version='2.0.0'`, `lx.env='mobile'`, `EVENT_NAMES={request,inited,updateAlert}`，绑定 `__lx_native_call__`（`init`, `request`, `cancelRequest`, `response`, `showUpdateAlert`）、`__lx_native_call__set_timeout`、`utils_{str2b64,b642buf,str2md5,aes_encrypt,rsa_encrypt}`（错误哨兵 `''` / `'[]'`）。
  - 宿主经 `__lx_native__(key, 'request', ...)` 下发 `musicUrl`/`lyric`/`pic`（仅允许 `kw,kg,tx,wy,mg` 执行 `musicUrl`、`local` 执行 `musicUrl,lyric,pic`，校验 HTTP(S) URL 长度 `<= 2048`；元数据限 `6s`，URL 限 `20s`）。脚本请求强制 `Accept: application/json` 与 Chrome 69 WOW64 UA，默认 `13s` 封顶 `20s`（连接 `6s`、读写 `15s`），未知体积流式上限 `4 MiB`，返回值保持 `(err, resp, body)` 与 abort 闭包。
- **三路隔离 `HostHttp`**：SDK/Catalog（`64 / 16` + 内存 CookieJar）、User Script（`32 / 8` 无 CookieJar，DNS 与重定向前置拦截 loopback/内网/link-local/本地域名，仅测试夹具或用户显式放行主机例外）、LX Sync（独立连接池与自建局域网策略）。通过 `IOHttpClientAdapter` + `HttpClient.connectionFactory` 先 IPv4 后 IPv6 建连并绑定 `CancelToken`，有意识执行 BOM/声明字符集解码，签名媒体 URL/凭据/Cookie 严禁写入日志。

---

## 七、音频引擎（WASAPI / DSP / Crossfade）与存储同步（SQLite / `.lxmc` / LX Sync v4）

### 7.1 Windows 音频后端（`media_kit 1.2.6` + `media_kit_libs_windows_audio 1.0.9`）
- `media_kit_libs_windows_audio 1.0.9` 锁定 2023-09-24 x64 `libmpv`；D1b 必须实测 `mpv-version`、滤镜（`equalizer`/`extrastereo`/`crossfeed`/`alimiter`）、编解码器（FLAC/24-bit/ALAC/MP3/AAC/M4A）及热切；若旧二进制缺项则保持 `media_kit` 主包并以项目内受控音频专用 `libmpv` 替换封装层（单 DLL、零运行时下载）。

| 操作 | libmpv 契约 |
| :--- | :--- |
| 初始化 | `vid=no`, `audio-exclusive=no`, `audio-fallback-to-null=no`, `gapless-audio=weak`, `audio-device=auto`；起播验证 `current-ao=wasapi` |
| 设备发现与切换 | 读取 `audio-device-list`（`{name,description}`），提供 `auto` 与透传 `wasapi/...` ID；调用 `setAudioDevice` 并观测重启/设备列表/错误事件 |
| DSP 与控制 | `mpv_command(["af","set",graph])` / `["af","clr",""]`（失败回滚上次有效图或旁路）；`volume=0..100`、`pause=yes/no`、`seek <sec> absolute+exact` |
| 请求头与流缓存 | `Media(uri, httpHeaders: headers)` 文件级隔离；若重定向或同 URI 异头发生串扰则切入本地受限 Dart Loopback Range 中继；`cache=auto`, `demuxer-max-bytes=67108864`, `demuxer-max-back-bytes=16777216`, `cache-on-disk=no` |

- **设备拔出/切换流**：与队列变更串行，保存当前 URI/请求头/进度/暂停态/DSP，取消过渡并将双槽切至目标设备（等待 `<= 2s`）。若原选设备消失，运行时切回 `auto`（UI 保留原偏好并标记不可用），仅在重载失败或无声时单次重开定位；设备回归时列出但需用户主动切回。可选字节完整缓存（D4）采用 `512 MiB` LRU + `.part` 原子发布，并与永久下载目录严格分离。

### 7.2 10 段均衡器、空间增强与限幅器（`EqGraph`）
- 镜像 Android 字段 `enabled, activePresetId, bandGainsDb, bassBoost, vocalClarity, spatialWidth, preampDb, customPresets` 及 `AudioEffectModels.kt` 预设；单曲覆盖按规范 `trackId` 存储完整快照（含显式 `enabled: false`），桌面额外提供 `enhancerMode: off | wide | headphones`。
- 轮廓叠加与 Android 一致：Bass `[5.5,4.5,2,-0.8,0,0,0,0,0,0]`、Vocal `[0,0,-1,-1.8,-0.5,0.8,2.5,3,1.5,0.5]`、Air `[0,0,0,-0.6,-0.4,0,0.4,0.8,1.6,2]`，逐频段求和夹紧 `±12 dB`，前级增益 `inputGainDb = clamp(preampDb - min(maxPositiveGain * 0.65, 9), -15, 3)`。
- 中心频点 `31,62,125,250,500,1000,2000,4000,8000,16000` Hz（仅生成 `f < sampleRate / 2` 且非零频段）：
  `lavfi=[volume=<inputGainDb>dB,equalizer=f=<f>:t=o:w=1:g=<g>,...]`，`wide` 追加 `extrastereo=m=1.25:c=0`，`headphones` 追加 `crossfeed=strength=0.2:range=0.5:slope=0.5:level_in=0.9:level_out=1`（仅双声道），末尾统一挂载 `alimiter=limit=0.89125:attack=1.5:release=80:level=0`；交互拖动去抖 `> 50ms`，切换声道前预注入。

### 7.3 双槽等功率 Crossfade 与连续专辑豁免
- 默认关闭，默认时长 `4s`（范围 `1–12s`）；于结束前 `window + 6s` 启动下一曲解析，短于 `window + 3s` 跳过淡变。
- **共享 WASAPI 双槽真叠加**：两台音频实例就绪后应用等功率包络 `out = cos(π * t / 2)`、`in = sin(π * t / 2)`（`t = clamp(elapsed / window, 0, 1)`）及重叠余量分母 `max(1, out + in)`，完成后单次提交新曲并同步更新 SMTC/歌词/持久队列；若备槽未就绪则维持主槽满音量至 EOF 后切歌，第二槽打开失败则降级单槽淡出/替换/淡入。Seek/切歌/暂停/切源/切设备/队列变更时确定性清理双槽。
- **连续专辑规则（Sequential-Album Bypass）**：`ORDER` 模式下前后曲同源且同具体 `albumIdentity` 且音轨序号严格连续（含已声明跨碟连续）时，**豁免 Crossfade**，在同格式兼容条件下走 `gapless-audio=weak` 平滑衔接（不从标题或人工重排列表推测连续性）；`SINGLE_STOP` 豁免、`SINGLE` 按普通单曲循环处理。

### 7.4 SQLite V1 存储、`.lxmc` 备份与 LX Sync v4
- **SQLite（`sqlite3 3.1.1` Native Asset + 专用 DB Isolate）**：启用 `PRAGMA foreign_keys=ON`、`journal_mode=WAL`、`synchronous=NORMAL`、`busy_timeout=5000`。每个迁移版本单事务包覆；队列、有序 `queue_entries` 与游标同事务落库，播放态每 `5s` 及暂停/Seek/切歌/退前检查点；崩溃恢复置为暂停态且将签名流媒体 URL 视作瞬态；凭据通过 Windows DPAPI 加密并绑定规范化 `baseUrl + /id`。

| V1 数据表 | 核心不变量与索引 |
| :--- | :--- |
| `tracks(id,source,wire_json,updated_at)` | 主键规范 ID；解析新版本 JSON 并保持 DTO 成员序 |
| `playlists(id,name,builtin,source,source_list_id,cover_url,position,updated_at)` | 预置 `default`/`love`（置前排序）；保留 `temp` 用于瞬态播放 |
| `playlist_tracks(playlist_id,track_id,position,wire_json)` | 复合主键防重；外键 `CASCADE`；索引 `(playlist_id,position,track_id)`；`love` 定义喜爱列表 |
| `folders(id,name,position,created_at)` / `folder_items(folder_id,playlist_id,position)` | 成员与移动原子事务；单歌单至多归属一文件夹；排除保留 ID |
| `pins(id,payload_json,position)` | 上限 6 项；类型 `LOCAL_PLAYLIST|ONLINE_PLAYLIST|LEADERBOARD`，动作 `OPEN|PLAY|SHUFFLE`；覆盖时清理孤立本地置顶 |
| `history(id,track_id,played_at)` | 时间索引与有界保留；仅在可播曲目提交时插入，设备切换失败恢复不重复写入 |
| `queue_state(singleton,active_entry_id,position_ms,mode,context_json)` / `queue_entries(...)` | 独立 `entry_id` 序号；模式 `ORDER|SHUFFLE|SINGLE|SINGLE_STOP` |
| `download_jobs(id,track_id,quality,state,bytes,total_bytes,local_path,validator,updated_at)` | `queued/downloading/complete/failed`；关闭/重命名 `.part` 后提交，启动清理孤立 `.part` |
| `track_eq(track_id,settings_json)` / `custom_lyrics(track_id,lyric_json)` | 类型校验 JSON；缺省即继承全局，显式 `enabled:false` 为旁路 |
| `user_scripts(id,metadata_json,script,content_hash,created_at)` | 唯一激活脚本 ID 存于设置，脚本存在性与选择状态同事务变更 |
| `settings(key,version,value_json)` / `kv_cache(key,value_json,expires_at)` | 类型化 UPSERT 与过期索引；严禁在 `settings` JSON 存储授权码或密钥 |

- **`.lxmc` 与 JSON 备份编解码**：
  - `decodeBackup(Uint8List bytes) -> ParsedBackup`：依据魔数 `1f 8b` 识别 gzip（解压后与未压缩文件均硬限 `32 MiB`），UTF-8 解码后剥离单个 BOM 与空白，兼容单层外包 JSON 字符串。
  - 支持全部 10 种类型：`playList_v2`, `playList`, `allData_v2`, `allData`, `playListPart`, `playListPart_v2`, `defautlList`, `defaultList`, `loveList`, `dislikeList`；built-in 数组/对象强制归入 `default` / `love`，跳过 `temp`，合并时保留已有歌单名称与远端字段，同一事务落库非空 dislike 规则。
  - `parseFlexibleTrack(JsonObject value)`：精准复刻 Android V1/V2 回退 ID 算法（`kg` `${songId}_$hash` 特例、`${source}_$songId`、以及 `${name}_${singer}` UTF-16 无符号 32 位 Java 哈希）、`types/_types → qualitys/_qualitys` 合并序与 `flac32bit → flac24bit` 归一化。
  - `encodePlaylistBackup(snapshot, {required bool gzip})`：导出无 BOM 紧凑 UTF-8 `{type:'playList_v2',data:[...]}`（覆盖内置 `default`/`love` 与全部自定义歌单）；**严禁**通过备份导入应用设置、脚本、凭据或本地可执行动作。
- **LX Sync v4 协议与状态机**（`idle → hello/id → auth → socket → connected → synced`）：
  1. **端点规范化与握手**：去除末尾 `/`（保留子路径），支持显式自托管 `http`/`ws`（默认 `https`/`wss`）；校验 `GET /hello`（精确等于 `Hello~::^-^::~v4~`）与 `GET /id`（前缀 `OjppZDo6`）；`4xx` 终止重连。
  2. **已存凭据鉴权**：用 Base64 解码密钥对 `lx-music auth::<deviceName>` 做 AES-ECB-PKCS7 加密，带 `i:<clientId>` 与 `m:<cipherBase64>` 头请求 `GET /ah`，解密比对 hello 文案；终态失效则清除旧密钥并回落配对码。
  3. **首次配对码鉴权**：取 trim 后授权码 MD5 前 16 位小写 hex 作 AES 密钥，生成 RSA 2,048 位密钥对并加密 `lx-music auth::\n<publicKey>\n<deviceName>\nlx_music_mobile`（仅带 `m` 头请求 `/ah`）；RSA-OAEP-SHA1/MGF1 解密响应并 DPAPI 加密持久化（绑定 `baseUrl + /id`）。
  4. **WebSocket 与重连**：`/socket?i=<urlEncoded clientId>&t=<urlEncoded AES(key,'lx-music connect')>`（query 传参，非 header）；文本 `ping` 重置 `31s` 看门狗（不回应用层 pong）；异常断开按 `2, 4, 8, 16, 30s` 退避重连（`finished` 重置），收到 `1000` / `4100` / 主动断开或终态错误停止重连。
  5. **帧格式**：出站 JSON `String.length > 1024`（UTF-16 码元）时压缩为 `cg_ + Base64(gzip(UTF-8))`（解压上限 `16 MiB`，解析失败以 `4100` 关闭）；忽略畸形 RPC，响应返回 `{name, error: null, data}` 或 `{name, error: message}`。同步作用域仅限歌单与 dislike 规则，本地设置/下载/队列/单曲 EQ/自定义歌词/脚本/文件夹/Pins 保持本地私有。

| LX Sync RPC 组 | 方法与兼容行为 |
| :--- | :--- |
| **Lifecycle** | `getEnabledFeatures` 仅在服务端特性等于 `1` 时返回 `list`/`dislike`（`{skipSnapshot:false}`）；`finished` 重置重连退避；`onFeatureChanged` 返回 null |
| **Snapshot** | `{list,dislike}_sync_{get_md5,get_sync_mode,get_list_data,set_list_data,finished}`；模式 `merge_local_remote`；JSON 键序 `defaultList,loveList,userList`，严格保留显式 null 与紧凑 UTF-8 MD5 |
| **`onListSyncAction`** | 门控于 `list_sync_finished`；支持 `list_data_overwrite`, `list_create`, `list_remove`, `list_update`, `list_update_position`, `list_music_overwrite`, `list_music_add`（用 `id`, 尊重 `addMusicLocationType:'top'`）, `list_music_move`（`fromId/toId`）, `list_music_remove`, `list_music_update`, `list_music_clear`, `list_music_update_position`（`listId`） |
| **`onDislikeSyncAction`** | 门控于 `dislike_sync_finished`；支持 `dislike_data_overwrite`, `dislike_music_add`（有序去重并集）, `dislike_music_clear` |

---

## 八、多窗口 IPC、系统控制与 `pubspec.yaml` 清单

### 8.1 多窗口 `v=1` IPC、SMTC、热键与托盘
- **实例互斥与生命周期**：Win32 命名局部互斥体 + 同用户唤醒消息将二次启动导向主窗口；子窗口通过 `WindowController.create(hiddenAtLaunch: true, arguments: ...)` 启动，主窗口退出自动关闭全部子窗，关闭子窗不影响播放，位置恢复强制夹紧至当前显示器可见工作区。
- **`v=1` IPC 信封**（子窗口仅收脱敏投影：当前歌词与默认 50 行队列窗口，**严禁下发播放源 URL、同步凭据、脚本源码**）：

```text
hello   {v:1, windowId, role, lastRevision} -> {v:1, sessionId, revision, snapshot}
update  {v:1, sessionId, revision, snapshot} -> ack              // 仅接收更新的 revision
clock   {v:1, sessionId, playbackGeneration, positionMs, durationMs, playing, rate} -> ack // <= 10Hz
command {v:1, sessionId, windowId, requestId, op, args} -> {requestId, ok, revision, error?} // requestId 幂等去重
```

- **系统集成与退出顺序**：
  - `SMTCWindows.initialize()` 由主引擎唯一持有，更新 `updateMetadata` / `setPlaybackStatus` / `setTimeline` / `setPosition`，订阅 `buttonPressStream` 映射 `play/pause/previous/next/stop`（`1.1.0` 不暴露系统进度拖动流，如有需要后续补窄 WinRT 桥）。
  - `hotkey_manager 0.2.3` 注册全局快捷键并提供冲突反馈；原生媒体键默认走 SMTC，避免重复触发。
  - `tray_manager 0.5.2` 提供 `显示主窗口 / 播放暂停 / MiniPlayer / 桌面歌词 / 解锁歌词 / 退出`；退前依次解绑热键监听 → 关闭子窗口 → 落盘队列检查点 → 销毁 SMTC / Audio / SDK / DB。

### 8.2 锁定依赖清单（`apps/desktop/pubspec.yaml` 目标态）
> **A1 审批门禁**：当前仓库 `apps/desktop/pubspec.yaml` 仅含 Flutter SDK 与 `material_ui` 占位依赖。在 D1b 实际修改 `pubspec.yaml`、执行 `flutter pub get` 或提交 `pubspec.lock` 前，必须取得用户明确确认。

```yaml
name: irisonic_desktop
description: Irisonic music player for Windows.
publish_to: 'none'
version: 0.1.0+1
environment:
  sdk: '>=3.14.0 <4.0.0'
  flutter: '>=3.50.1 <4.0.0'
dependencies:
  flutter:
    sdk: flutter
  media_kit: 1.2.6
  media_kit_libs_windows_audio: 1.0.9
  smtc_windows: 1.1.0
  hotkey_manager: 0.2.3
  tray_manager: 0.5.2
  window_manager: 0.5.1
  flutter_acrylic: 1.1.4
  desktop_multi_window: 0.3.1
  dio: 5.9.0
  cookie_jar: 4.0.9
  ffi: 2.1.4
  pointycastle: 4.0.0
  sqlite3: 3.1.1
  path: 1.9.1
  path_provider: 2.1.5
  file_selector: 1.0.4
dev_dependencies:
  flutter_test:
    sdk: flutter
  integration_test:
    sdk: flutter
  flutter_lints: 6.0.0
flutter:
  uses-material-design: true
  assets:
    - assets/sdk/music-sdk-bundle.js
    - assets/sdk/user-api-preload.js
    - assets/tray/irisonic.ico
  shaders:
    - assets/shaders/cover_fluid.frag
```

---

## 九、分波次实施路线与验收门禁（D1a → D5）

每波次子任务均须遵循 TDD（先红测再实现后转绿）与 A3 单文件 `<= 500` 行上限；`flutter build windows --debug` 为集成基线，发布候选须通过 `--release` 与洁净 Windows 11 x64 实机冒烟。

### Wave D1a — 纯 Flutter SDK 骨架与 Tahoe 视觉基底（不改动 `pubspec.yaml`）
- **文件范围**：`lib/main.dart`、`lib/app/{bootstrap,primary_app,secondary_app}.dart`、`lib/core/{model,async,theme,glass,shaders,audio,sdk,window}/` 纯 Dart 模型与契约、`lib/features/shell/`、`assets/shaders/cover_fluid.frag`、`test/{core,theme,shell,bootstrap_test}.dart`。
- **核心交付**：`AppBootstrap.start(WindowRole)` 角色隔离（`secondary_role_does_not_open_primary_ports`）；不可变 `MusicInfo` / `CatalogModels` / `AudioEffectModels`；`CancelToken` / `SerialExecutor`；Liquid Glass 令牌/材质/同心圆角/四弹簧；`cover_fluid.frag` 与回退；Tahoe 三区壳体。
- **验收门禁**：`flutter analyze` 零告警、`flutter test` 全绿（仅依赖 Flutter SDK）。

### Wave D1b — 锁定依赖、QuickJS-NG DLL 与原生探针（需 A1 审批）
- **文件范围**：`pubspec.yaml`、`pubspec.lock`、`windows/runner/CMakeLists.txt`、`windows/runner/quickjs/`、`windows/third_party/`、`integration_test/native_probe_test.dart`。
- **核心交付**：A1 审批后锁定全部原生/网络/存储依赖；独立 CMake 构建 `quickjs-ng v0.11.0` → `irisonic_qjs.dll`；实现 `NativeProbe.run()` 验证 `mpv-version`、`equalizer`/`extrastereo`/`crossfeed`/`alimiter` 滤镜、WASAPI 输出与 FLAC/ALAC/MP3/AAC 解码、SQLite 打开读写及 `SMTCWindows` 加载；若 2023-09-24 libmpv 缺项则按 7.1 方案替换可控音频专用 DLL。
- **验收门禁**：`flutter --version`、`flutter doctor -v`、`flutter pub get`、`flutter analyze`、`flutter test`、`flutter test integration_test/native_probe_test.dart -d windows`、`flutter build windows --debug` 与 `--release`；记录所有随包 DLL SHA-256 与许可声明。

### Wave D2 — 共享 SDK、不可信脚本桥与直连目录
- **文件范围**：`lib/core/sdk/{script_host,sdk_bridge,user_api_bridge,host_http,host_crypto}.dart`、`lib/core/sdk/catalog/`、`lib/features/{discover,charts,search,detail}/`、`assets/sdk/`、`test/{sdk,catalog}/`。
- **核心交付**：打包 `music-sdk-bundle.js` 并复制 `user-api-preload.js`；两套隔离 QuickJS Isolate 与 `HostHttp` 三路客户端；`OnlineCatalogClient` 与聚合/缓存；绑定首页、排行榜、搜索与详情页。
- **重点单测与门禁**：`script_switch_discards_late_http_and_timer`、`script_form_binary_and_http_error_match_android`、`sdk_all_orders_kw_kg_tx_wy_mg`、`catalog_all_keeps_equal_name_from_distinct_sources`、`legacy_album_song_id_numeric_coercion`；通过 `flutter analyze`、`flutter test test/sdk test/catalog`、`flutter build windows --debug` 与 Android 路由回放比对。

### Wave D3 — Windows 音频、DSP 与双槽 Crossfade
- **文件范围**：`lib/core/audio/`、`lib/features/{player,lyrics,audio_fx}/`、`test/audio/`、`integration_test/playback_test.dart`。
- **核心交付**：`media_kit` WASAPI 后端、热插拔路由与受限本地 Range 中继（按需）；`TrackUrlResolver` 阶梯解析与 20m 缓存；10 段 EQ/Enhancer/Limiter `lavfi` 图；双槽等功率 Crossfade 与 `ORDER` 连续专辑豁免。
- **重点单测与门禁**：`endpoint_unplug_during_crossfade_advances_once`、`ordered_consecutive_same_album_bypasses`、`shuffled_duplicate_album_names_fade_when_eligible`、`eq_override_off_bypasses_enabled_global`、`stale_resolver_does_not_open`；通过 `flutter test test/audio`、`integration_test/playback_test.dart -d windows`（双槽叠加采集、HTTP Range 与无损样本）及 `--debug`。

### Wave D4 — SQLite 存储、`.lxmc` 备份与 LX Sync v4
- **文件范围**：`lib/core/storage/`、`lib/core/sync/`、`lib/features/{library,settings}/`、`test/{storage,sync}/`。
- **核心交付**：SQLite V1 专用 Isolate 与迁移；Windows DPAPI 凭据存储；`decodeBackup`/`encodePlaylistBackup` 与 `parseFlexibleTrack`；`SyncSession` 与 `LxSyncReducer`；`512 MiB` LRU 媒体缓存与 `.part` 下载管理；绑定资料库 5 视图与设置。
- **重点单测与门禁**：`legacy_backup_round_trip_preserves_music_and_order`、`gzip_over_limit_leaves_revision_unchanged`、`sync_headers_auth_and_socket_query_match`、`sync_frame_boundary_1024_utf16_units`、`disconnect_discards_old_generation_frame`、`sync_transaction_failure_rolls_back_order_and_data`；通过 `flutter test test/storage test/sync`、`--release` 与 Android↔Desktop 双向备份/LX Sync v4 实机对拍。

### Wave D5 — 多窗口、桌面歌词、系统控制与发布冒烟
- **文件范围**：`lib/core/window/`、`lib/features/{shell,mini_player,desktop_lyrics,settings}/`、`windows/runner/` 壳体适配、`test/window/`、`integration_test/windows_shell_test.dart`。
- **核心交付**：`WindowBridge` `v=1` IPC；MiniPlayer（`Ctrl+Shift+M` 三形态）与鼠标穿透桌面歌词（`Ctrl+Alt+U`、`WS_EX_TRANSPARENT` + 托盘/热区解锁）；`SMTCWindows` / `tray_manager` / `hotkey_manager` / 单实例互斥；完整性能护栏压测。
- **重点单测与门禁**：`stale_window_epoch_resubscribes_without_replaying_command`、`locked_overlay_is_recoverable_after_monitor_change`、`one_media_key_advances_once`、`secondary_close_leaves_primary_playing`；通过 `flutter test test/window`、`integration_test/windows_shell_test.dart -d windows`、`flutter build windows --release` 及洁净机全套冒烟（双 WASAPI 切换、跨进程点击穿透、DPI 迁移、核显 P95 帧时与开源许可附包）。
