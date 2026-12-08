# 洛雪音乐原生版 — Apple Music iOS 26 / iPadOS 26 终版工程设计规范与实施蓝图

> **文档定位**：本规范整合了 **Apple 官方 WWDC25（Session 219 / 323 / 356）与 HIG**、**iOS 26 / iPadOS 26 正式版实测拆解**、**AMLL & AndroidLiquidGlass / Haze 开源源码核验**以及 **`native-android` 现有 19 个 UI 文件（13,060 行）逐行审计**，并结合已确认的产品决策，作为后续所有 UI 升级与音效开发的**唯一设计真源（SSoT）**。
>
> **已锁定产品决策**：
> 1. **纯正原生 iOS 26 / iPadOS 26 Apple Music 布局与交互**为唯一标杆，全面废止早期 [DESIGN_V2_SPEC.md](./DESIGN_V2_SPEC.md) 中来自 Apple Music Android 测试版的残留设计。
> 2. **音效系统采用轻量全机型路线**：纯 Kotlin Media3 `AudioProcessor` 浮点 DSP + 16+ 丰富预设 + 用户自定义 10 段 EQ 与 3 维氛围微调 + 手机系统杜比快捷入口（不引入 NDK/C++ 重型发烧库）。

---

## 一、历史冲突裁决（统一唯一真源）

当前仓库并存的 `DESIGN_V2_SPEC.md` 与 `APPLE_MUSIC_IOS26_RESEARCH.md` 在 5 处关键设计上互相打架，现统一裁决如下：

| 冲突点 | 已废止旧约定（`DESIGN_V2_SPEC.md`） | 终版唯一标准（纯正 iOS 26） | 代码现状落点 |
| :--- | :--- | :--- | :--- |
| **设计标杆** | 混用 Android 测试版截图 + MeiloX + HIG | 仅以原生 iOS 26 / iPadOS 26 Apple Music 为标杆 | `PlaylistDetailScreen.kt:692` 仍沿用 Android 三键 |
| **详情页主按钮** | 左暗圆 `🔀` + 中纯白胶囊 `▶ 播放` + 右暗圆收藏/下载 | **等宽双胶囊 `▶ 播放`（主题红主强调）+ `🔀 随机播放`**；收藏/下载/更多统一收进顶栏独立玻璃圆钮，更多图标统一水平 `···` | `PlaylistDetailScreen.kt:692` |
| **玻璃按钮按压反馈** | 统一缩至 `0.92x` | 玻璃导航/工具圆钮按压呈轻微抬升/膨胀（`1.04x`）+ 由内而外提亮；大卡片与内容行保持克制微压（`0.97x–0.985x`） | `LiquidTouch.kt:66` |
| **宽屏切换歌词/队列** | 大封面缩入顶部 `48dp` 迷你头 | Expanded/宽屏下左栏保留完整封面+进度条+播控，以 `SpringGentle` 平滑左移至 `42%–45%`，右栏全高滑出歌词/队列 | `PlayerOverlay.kt:292` 已部分接入，窄屏与宽屏比例待收口 |
| **搜索入口形变** | 仅底栏圆钮变形全宽框 | 手机端右侧独立搜索圆钮可形变或直达搜索页；iPad 顶栏尾部搜索图标支持横向扩展输入 | `LiquidAdaptiveShell.kt:264` 均跳独立页 |

---

## 二、设计令牌、光学材质与分级渲染架构

### 2.1 Dynamic Type 11 档排版映射（HIG Typography 一手标准）

Compose 统一以 `sp` 接入系统字体缩放，所有**实时变化数字**（播放进度、倒计时）与**纵向对齐序号/时长列**必须显式声明 `fontFeatureSettings = "tnum"`（等宽数字防抖动）。

| iOS Text Style | 字号 (`sp`) | 默认字重 | 强调字重 | 行高 (`sp`) | 项目映射用途 |
| :--- | :---: | :--- | :--- | :---: | :--- |
| **Large Title** | `34` | Regular | **Bold** | `41` | 页面顶部大标题（发现/排行/资料库/设置） |
| **Title 1** | `28` | Regular | **Bold** | `34` | 宽屏主歌词（`28–34sp`）、详情页大标题 |
| **Title 2** | `22` | Regular | **Bold** | `28` | 分区标题（配 `›` 箭头）、手机主歌词基准 |
| **Title 3** | `20` | Regular | Semibold | `25` | 播放页歌名、详情页次级大标 |
| **Headline** | `17` | **Semibold** | Semibold | `22` | 顶栏折叠居中标题、弹窗标题、主按钮文案 |
| **Body** | `17` | Regular | Semibold | `22` | 曲目主标题、设置项主文案 |
| **Callout** | `16` | Regular | Semibold | `21` | 详情简介、歌词译文（`15–17sp`） |
| **Subhead** | `15` | Regular | Semibold | `20` | 曲目副标题/歌手名、歌单卡片标题 |
| **Footnote** | `13` | Regular | Semibold | `18` | 歌词罗马音/音译、卡片副标题、辅助说明 |
| **Caption 1** | `12` | Regular | Semibold | `16` | 元信息眉标（流派/年份/无损）、进度条时间戳（`tnum`） |
| **Caption 2** | `11` | Regular | Semibold | `13` | Tab 标签、音质微胶囊、最小辅助标识 |

### 2.2 iOS 系统语义色阶（HIG Color — Light / Dark Base / Dark Elevated）

| 语义 Token | Light (Default) | Dark (Base) | Dark (Elevated — 弹窗/浮层/分屏) | 现有代码差距 |
| :--- | :--- | :--- | :--- | :--- |
| `systemBackground` | `#FFFFFF` | `#000000` | `#1C1C1E` | 当前浅 `#F5F5F8` / 深 `#0B0B0E` 偏灰，需向纯白/OLED 纯黑校准 |
| `secondarySystemBackground` | `#F2F2F7` | `#1C1C1E` | `#2C2C2E` | 卡片底板与次级容器 |
| `tertiarySystemBackground` | `#FFFFFF` | `#2C2C2E` | `#3A3A3C` | 嵌套输入/胶囊背景 |
| `systemGroupedBackground` | `#F2F2F7` | `#000000` | `#1C1C1E` | 设置页等分组底层画布 |
| `label` | `#000000` | `#FFFFFF` | `#FFFFFF` | 最高对比主文本 |
| `secondaryLabel` | `#3C3C43` @ 60% | `#EBEBF5` @ 60% | `#EBEBF5` @ 60% | 歌手、副标题、元信息 |
| `tertiaryLabel` | `#3C3C43` @ 30% | `#EBEBF5` @ 30% | `#EBEBF5` @ 30% | 占位提示、弱标签 |
| `separator` | `#3C3C43` @ 29% | `#545458` @ 60% | `#545458` @ 60% | 列表细分割线（`0.5dp`） |
| **品牌主红（Accent）** | `#FA2D48` | `#FF375F` | `#FF375F` | 仅用于唯一主 CTA 与激活态，严禁满屏滥用 |

### 2.3 Concentricity（同心圆角）共享数学公式

WWDC25 Session 356 明确三类形状：`Fixed` / `Capsule` / `Concentric`。在项目底座中统一提供：

```kotlin
fun concentricCornerRadius(outerRadius: Dp, padding: Dp, minimum: Dp = 8.dp): Dp =
    (outerRadius - padding).coerceAtLeast(minimum)
```

全项目所有嵌套容器（底栏外胶囊与内选中浮片、顶栏胶囊、分段控件、弹窗与内部按钮、Sheet 与底部主按钮）必须调用同一公式，消灭散落硬编码。

### 2.4 Liquid Glass 三级硬件自适应架构（零新增第三方依赖）

> **关键约束**（综合 WWDC25 Session 219 + `Kyant0/AndroidLiquidGlass` + `chrisbanes/haze` 源码核验）：
> - 本项目 `minSdk = 24 / targetSdk = 34 / compileSdk = 35 / haze = 1.1.1`，**无需引入外部 backdrop 库或升级 Haze 2.x**；在 API 33+ 直接内联 ~150 行 Kotlin + AGSL `RuntimeShader` 即可获得真光学边缘折射。
> - **单屏硬性性能预算**：同时活跃的实时模糊/折射玻璃层 **≤ 3 个**（仅限：① 顶栏/导航胶囊、② 底部悬浮 Dock/MiniPlayer、③ 当前活跃弹窗或按压滑块）。`LazyColumn` 列表项与内容卡片**严禁**使用实时玻璃。
> - **`Regular` vs `Clear` 严格分离**：业务代码必须显式声明材质语义枚举（`LiquidGlassVariant.Regular` / `LiquidGlassVariant.Clear`），**同一局部控件组严禁混用**；`Clear` 仅用于全屏媒体/播放页，且亮底图自动叠加 **35% 深色暗化护栏**；滚过明暗图片时按滚动速度阈值防抖，避免图标高频闪烁反转。

| 渲染分级 | 系统条件 | 模糊与折射实现 | 高光与色散 |
| :--- | :--- | :--- | :--- |
| **Tier 1（完全体光学折射）** | `API >= 33`（Android 13+） | Haze / 离屏 `GraphicsLayer` 背景 → `createBlurEffect` → `ColorMatrix` 饱和度提鲜 `1.3–1.45×` → **链式 AGSL `RoundedRectRefraction`**（SDF 圆角距离场，内部平坦区早退直通，仅边缘 `12–20dp` 带做透镜法线偏移采样） | AGSL `45°` 方向镜面高光（`BlendMode.Plus`）；**默认关闭 7 采样色散**，仅在底栏拖拽透镜 / 滑块 Loupe 按压态开启轻度色散 |
| **Tier 2（硬件模糊降级）** | `API 31–32`（Android 12/12L） | 复用 Haze 1.1.1 `RenderEffect.createBlurEffect`（禁多步渐进抖动 + 监听滚动/变化清缓存避开 API 31 残影 Bug）+ `ColorMatrix` 提鲜 | `45°` 菲涅尔线性渐变描边（顶白 `0.45f` → 底白 `0.15f`）+ `1dp` 内微光 |
| **Tier 0（低版本兼容）** | `API 24–30` | 关闭实时模糊，使用贴合封面/主题色的细腻半透明渐层 Scrim | 同 Tier 2 静态渐变描边，确保 60fps 与零崩溃 |

- **`ScrollEdgeEffect`（替代旧硬分割线）**：在 `StandardPage` 与详情页顶部/底部安全区引入 `.soft` 渐隐边缘过渡层，取代当前通用页面完全缺失顶部边缘柔化的状态。

---

## 三、核心动画、手势物理与播放/歌词引擎规格

### 3.1 四档统一弹簧底座（沿用 `LiquidMotion.kt`）与补齐动效

| 动效档位 | 弹簧参数 | 覆盖交互 |
| :--- | :--- | :--- |
| `SpringSnappy` | `damping = 0.78f, stiffness = 520f` | 玻璃控件按压回弹、Tab 水滴透镜吸附、底栏收缩/展开变形、Context Menu `0.84f → 1.0f` 弹出 |
| `SpringGentle` | `damping = 0.86f, stiffness = 320f` | 详情 Push/Pop 底层 `-22%` 联动、MiniPlayer ↔ 全屏播放页展开、宽屏播放页左移双栏、Sidebar ↔ 顶栏切换 |
| `SpringBouncy` | `damping = 0.58f, stiffness = 420f` | 全屏封面 `1.0x ↔ 0.82x` 呼吸缩放 + 封面主色弥散投影收敛、红心收藏弹跳（`LiquidHeartButton` 接入播放页） |
| `SpringFluid` | `damping = 0.92f, stiffness = 220f` | 歌词滚动聚焦、流光背景跨色过渡、`immersiveTint` 融色 |

### 3.2 高识别度微交互清单（从静态升级到动态手感）

1. **底栏可拖拽液态水滴透镜（Draggable Glass Lens）**：
   - 展开态按住底栏横向滑动时，当前选中浮片膨胀为凸透镜水滴（放大折射 + 边缘高光 + 轻度色散），跟随指尖连续滑过各 Tab 并触发轻触觉，松手 `SpringSnappy` 吸附；
   - 收缩单行三段式时：**用共享弹簧过渡替代现有条件分支生硬切换**，`inline` 态严格隐藏副标题和“下一首”，且支持**轻点左 Tab 圆钮展开**或**长按左 Tab 圆钮横滑直切**。
2. **详情页全出血视差 & Overscroll 拉伸**：
   - 下拉越界时 Hero 封面以 `0.55f` 阻尼无缝向上放大（消除顶部白边）；上滑以 `0.45x` 视差收起并同步渐显顶栏 `ScrollEdgeEffect` 与居中紧凑标题；
   - 进入详情页时右上角圆钮组平滑过渡为详情上下文玻璃圆钮（收藏/更多 `···`）。
3. **Thumbless 进度条 & Audio Quality Badge**：
   - 常态 `4dp` 无拇指细胶囊 → 按住扩粗 `8dp` + 轨道高光 + 拖拽微光气泡；
   - 进度条下方正中放置可点击的 **Audio Quality Badge**（如 `Lossless · 网易云`），点击弹出轻量信息气泡（采样率/音源/实际音质，仅在音质解析完成后展示真实档位避免虚高），Crossfade 过渡瞬间切换为 `"Mixing"` 微提示。
4. **AMLL 动态流光封面背景（`MeshRenderer` + OkLab 管线）**：
   - 封面缩至 `32×32` 预处理：`contrast(0.4) → saturate(3.0) → contrast(1.7) → brightness(0.75)` 防灰蒙与过曝；
   - 提取 4 主色并在 **OkLab 空间**插值跨歌过渡（`800–1200ms`），独立 **30fps 节流循环**，**暂停播放即冻结动画零 GPU 功耗**；歌词页叠加 Reinhard/暗化护栏保证白字高对比度。
5. **AMLL 逐字/逐行歌词物理引擎**：
   - **动态 `posY` 弹簧**：`mass = 0.9`，按行间时长间隔自适应 `stiffness ∈ [170, 220]`、`damping = 2.2 * sqrt(stiffness)`（微过阻尼不回弹抖动；Seek/手势拖曳时关闭弹簧紧贴手指，松手 `500ms` 后自动回正）；
   - **Waterfall Stagger（瀑布交错）**：视口内自顶向下初始 `50ms` 步长，从目标行起每行按 `/ 1.05` 几何衰减；Seek 与手动拖曳时强制清零；
   - **距离衰减模糊**：焦点行 `0px`，按行距渐增并硬封顶 **`5px`**（仅视口可见邻近行，API < 31 退化为纯透明度衰减 `1.0 → 0.35`）；
   - **间奏三点呼吸动画（Interlude Dots）**：间奏主体时长 `≥ 910ms` 时出现，3 圆点 `80ms` 错峰淡入、`4000ms` 周期柔和缩放脉冲（`1.0 → 1.25`），退场平滑收缩淡出；
   - **翻译与音译**：保留左下角独立切换入口（原词 / 译文 / 音译 / 双显），宽屏主词字号提升至 `28–32sp`。
6. **Context Menu（长按上下文菜单，对齐 iOS 26 正式版）**：
   - 遵循 iOS 26 正式版实测变化：**菜单图标统一左对齐（Leading）**、增大圆角与分组间距（≤ 3 组，破坏性操作置底标红）、**不强行整屏重模糊背景**，顶部附曲目缩略信息头，锚点 `0.84f → 1.0f` 弹性弹出；支持 `Pin / 移至文件夹 / 下一首播放 / 加入队列 / 收藏到歌单 / 换源`。

---

## 四、全页面与全尺寸自适应规格（含审计缺陷根治）

### 4.1 曲目行语义严格区分（彻底根治“跳号 + 混排”）

| 详情页类型 | 左侧引导列 | 当前播放状态指示 | 是否显示单曲小封面 |
| :--- | :--- | :--- | :--- |
| **专辑页**（预留独立语义） | 连续轨道号（`tnum`）+ 热门圆点 `•` | 序号位柔和音柱（或行高亮），单曲不重复显示同一张专辑封面 | **否** |
| **歌单页**（本地/线上歌单） | 无序号 | **音柱半透明覆盖在 44dp 小封面上**（彻底消除“序号缺一位”的跳号错觉） | **是** |
| **榜单页**（Charts 详情） | 排名数字 `1, 2, 3...`（前三加粗主题红，`tnum`） | **音柱覆盖在 44dp 小封面上，保留左侧排名数字完整连续** | **是** |

- **同步修复已知视觉 Bug**：
  - `PlaylistDetailScreen.kt:744` 的 `GlassPlaceholderCover` 在深色模式下硬传 `darkOverride = false` 导致白底白音符反白 → 改为随 `LocalLiquidColors` 自适应深暗底色与图标色；
  - `SearchScreen.kt:411` 双分割线去重；
  - 宽屏详情双栏右栏补充专辑名与时长列（`tnum`）。

### 4.2 三档断点与宽屏骨架收口

| 断点 | 导航形态 | 底部 MiniPlayer 形态 | 业务页关键增强 |
| :--- | :--- | :--- | :--- |
| **Compact (`<600dp`)** | 底部 4-Tab 悬浮胶囊（含拖拽水滴透镜）+ 独立搜索圆钮；下滑缩为单行三段式 | 展开时双层独立悬浮；收缩时内联居中（仅封面+单行主标题+播/停） | 详情全出血封面 + 等宽双胶囊；资料库顶部 Pins（2×3）+ 歌单文件夹 |
| **Medium (`600–839dp`)** | 顶部居中悬浮 Tab 胶囊（**补齐左侧临时 Sidebar 呼出钮** + 尾部搜索钮） | 底部居中限宽（`maxWidth = 580dp`）**宽体三段式 MiniPlayer** | 详情横向 Hero；发现/资料库多列自适应网格 |
| **Expanded (`≥840dp` 非矮屏)** | 默认左侧 `256dp` Liquid Glass Sidebar（**补齐 `Edit`、可折叠 `Library` Pins 置顶区、`Playlists` 文件夹折叠展开、收起钮** + 背景延伸效应），可收起切回顶部悬浮 Tab 胶囊 | 在右侧内容区内水平居中（`maxWidth = 760dp`）**宽体三段式 MiniPlayer**（左：随机/上首/播停/下首/循环；中：封面+歌名/歌手+轻进度条；右：歌词/队列/音效快捷钮） | 详情左右 Sticky 双栏（左 `340dp` 封面与等宽双胶囊，右多列曲目表）；播放页左 `43%` 完整播控 + 右 `57%` 全高大字歌词/队列 |
| **Compact Height (`<480dp`)** | 禁用常驻 Sidebar，改用顶部紧凑悬浮 Tab 胶囊 | 紧凑悬浮 MiniPlayer | 播放页与详情页按安全区宽度智能切换左右双栏或超矮屏精简播控，空队列自动收起全屏恢复导航 |

---

## 五、轻量全机型音效系统规格（纯 Kotlin Media3 DSP）

不引入任何 NDK/C++ 库或第三方依赖，在 `cn.toside.music.liquid.player.dsp` 独立分层实现：

1. **核心浮点 DSP 引擎（`LiquidAudioProcessor : BaseAudioProcessor`）**：
   - 挂载位置：[LxPlaybackService.kt](./app/src/main/java/cn/toside/music/liquid/player/LxPlaybackService.kt) 自定义 `DefaultRenderersFactory.buildAudioSink()`，同时开启 `SPATIALIZATION_BEHAVIOR_AUTO`；
   - **10 段 Biquad 参量/图示均衡器**：`31 / 62 / 125 / 250 / 500 / 1k / 2k / 4k / 8k / 16k Hz`（`-12dB ~ +12dB`，增益切换按每帧平滑插值杜绝切换爆音）；
   - **3 维直觉氛围微调**（`0% ~ 100%`）：
     - `低音增强（Bass）`：80Hz 低架滤波动态补偿；
     - `人声清晰（Vocal Clarity）`：2.5kHz 存在感微提 + 250Hz 浑浊频段微削；
     - `空间声场（Spatial Wide）`：Mid-Side 立体声差值拓宽 + 轻量 BS2B 耳机交叉馈送防头中效应；
   - **防破音软限幅器（Soft Limiter）**：`tanh` 软削波与动态峰值保护，任何极端 EQ 组合都不破音；
   - **系统杜比/音效快捷入口**：调用 `AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL`（不具备面板时优雅提示）。
2. **16+ 内置预设 + 用户自定义持久化**：
   - **场景/氛围预设（6 组）**：原声关闭、影院环绕、Live 现场、深夜柔听、清澈人声、黑胶暖声；
   - **曲风预设（11 组）**：流行、摇滚、电子 / EDM、说唱 / Hip-Hop、古典、爵士、R&B、ACG / 轻音乐、低音增强、高音增强、原声吉他；
   - **用户自定义**：任选预设后拖动 10 段推子或 3 个氛围滑块即时生效，支持**保存为新自定义预设 / 覆盖 / 删除 / 一键归零**；配置持久化于 `SettingsStore`，在播放页「音效」液态玻璃浮层与设置页双入口实时同步。

---

## 六、代码规模治理（A3 红线）与分批实施路线（M1–M6）

### 6.1 现有超标大文件治理原则

审计发现 `ui/` 下有 **7 个文件超过 800 行硬红线**，后续绝不再向超标文件继续堆代码，而是在对应批次优先拆分模块化子文件：

| 文件 | 当前行数 | 治理安排 |
| :--- | :---: | :--- |
| `SettingsScreen.kt` | 1,755 | M5/M6 涉及设置项时先拆出分组子组件（播放/音效/外观/同步） |
| `LiquidGlassComponents.kt` | 1,533 | **M1 优先拆分**：按职责拆为 `LiquidGlassSurface.kt`、`LiquidGlassShaders.kt`、`LiquidControls.kt`、`LiquidTrackRow.kt`、`LiquidMeshBackground.kt` |
| `PlayerOverlay.kt` | 1,067 | **M4 拆分**：拆为 `PlayerOverlay.kt`（骨架编排）、`PlayerArtAndControls.kt`、`PlayerLyricsPane.kt`、`PlayerQueuePane.kt` |
| `PlaylistDetailScreen.kt` | 1,033 | **M3 拆分**：拆为 `PlaylistDetailScreen.kt`（骨架与视差）、`DetailHeroHeader.kt`、`DetailTrackList.kt` |
| `LockScreenActivity.kt` | 1,027 | 暂不涉本次核心主链路，记入遗留清单按需单拆 |
| `LiquidFloatingDock.kt` | 855 | **M2 拆分**：拆为 `LiquidFloatingDock.kt`（手机底栏+拖拽水滴透镜）与 `LiquidMiniPlayer.kt`（紧凑+宽体三段式） |
| `MainViewModel.kt` | 817 | M5 新增 Pins/Folders/音效状态时拆出独立协调器或子 StateHolder，不继续膨胀 |

### 6.2 六批渐进实施与验收路线

每一批均严格遵循：**检查点 → 契约锁定 → 子代理并行实施 → 主会话编译 + 单元测试 + Roborazzi 截图验收 + 独立审查**，每批结束均可独立打包验证：

| 批次 | 目标范围 | 核心产出与验收门槛 |
| :--- | :--- | :--- |
| **M1：底座重构 & 光学升级** | 规范落仓 + `LiquidTheme` + `LiquidGlassComponents` 拆分与 AGSL 折射 | 废止旧冲突文档；校准 iOS 语义色与 `tnum`；共享同心圆角公式；实现 `Regular`/`Clear` + 35% 护栏 + API 33+ AGSL 边缘折射 / API 31–32 降级；补齐 `ScrollEdgeEffect`；修复 `GlassPlaceholderCover` 深色反白。验收：编译 + 单测 + Roborazzi 11/11 通过。 |
| **M2：导航壳 & 宽屏满血** | `LiquidFloatingDock` 拆分 + `LiquidAdaptiveShell` | 手机底栏拖拽液态水滴透镜（折射+色散+吸附）；收缩态共享弹簧变形 & 隐藏副标题；宽体三段式 MiniPlayer（左播控/中曲目/右快捷工具）；Medium 侧栏呼出钮 + Sidebar 可折叠分区骨架。验收：手机/平板 Light & Dark 截图验证。 |
| **M3：详情页、发现/排行、搜索 & 菜单** | `PlaylistDetailScreen` 拆分 + `LiquidPopoverMenu` + `SearchScreen` | 详情页切换为纯正 iOS 26 **等宽双胶囊 `▶ 播放` + `🔀 随机`** + 顶栏玻璃圆钮与水平 `···`；下拉 Overscroll 拉伸 + `0.45x` 视差；严格区分专辑/歌单/榜单行语义并根治音柱跳号；Context Menu 左对齐图标 + 曲目预览头；修复搜索双分割线。 |
| **M4：全屏播放页 & AMLL 动效引擎** | `PlayerOverlay` 拆分 + `LiquidMeshBackground` + 歌词物理 | OkLab + `32×32` 预处理动态流光（30fps / 暂停冻结）；AMLL 动态 `posY` 弹簧 + Waterfall Stagger + `5px` 距离模糊 + 间奏三点呼吸动画；进度条下方可点击 Audio Quality Badge；封面主色弥散投影 + `LiquidHeartButton` 弹跳 + 宽屏 `28–32sp` 歌词。 |
| **M5：资料库 Pins + 歌单文件夹 + Crossfade** | `MusicModels` / Room / `SettingsStore` / `LibraryScreen` / Sidebar / `SettingsScreen` | Library Pins（上限 6 项 + `Tap Action` + 侧栏同步）；Playlist Folders（新建/移入/侧栏折叠展开）；设置页与队列接入 `Song Transitions`（关闭 / Crossfade）。 |
| **M6：轻量音效系统 & 真机全量回归** | `player/dsp/` 纯 Kotlin DSP + 音效面板 UI + 打包回归 | 10 段 Biquad EQ + 3 维氛围微调 + 软限幅防破音 + 16+ 预设 + 用户自定义保存 + 系统杜比入口；播放页/设置页液态玻璃音效面板；全量单测 + 截图基线更新 + Debug/Release APK 打包 + 小米 12 真机完整回归（含网易云音源与多尺寸分屏）。 |
