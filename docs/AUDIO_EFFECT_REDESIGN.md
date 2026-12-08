# Irisonic 一键音效重做方案

面向 Android 和 Windows Qt。用户从正在播放页进入音效，按听感目标选一个模式，可以和原声来回比较。现有 13 个条目包含原声，其余全部由固定十段 EQ 和双声道宽度构成。上一轮测量验证了响度落差缩小，真实歌曲的听感仍需验收。

## 厂商预设与做法

以下按可公开核实的产品、型号及文档覆盖范围记录。厂商页面公开了功能、部分原理及适用条件，具体曲线、混音权重和自适应参数通常未披露。

| 对照产品 | 可核实的预设与入口 | 公开做法及条件 |
|---|---|---|
| Apple Music / iTunes | Mac 和 Windows 文档列出 20+ 项。常见菜单包括曲风、低音增强和减弱、高音增强和减弱、人声增强、小扬声器、口语、深夜 | 均衡器独立于 Sound Enhancer 和跨曲响度统一 Sound Check。Dolby Atmos 依赖可用的 Atmos 歌曲及支持的播放条件。[Mac 帮助][apple-eq] · [iPhone 菜单记录][apple-menu] · [Atmos][apple-atmos] |
| 索尼 Sound Connect，WF-1000XM5 文档 | Bright、Excited、Mellow、Relaxed、Vocal、Treble Boost、Bass Boost、Speech，另有试听选择向导 | 前八项是 EQ 预设。向导在播放音乐时让用户用听感选择偏好。DSEE 属于另一个信号增强功能。[索尼][sony] · [试听向导][sony-find] · [DSEE][sony-dsee] |
| 三星 Galaxy Buds FE | Normal、Bass boost、Soft、Dynamic、Clear、Treble boost | 耳机均衡器预设。Galaxy 手机上的 Adapt Sound、Dolby Atmos 和兼容耳机的 360 Audio 属于各自的功能，依型号及输出而变。[Buds FE][samsung-buds] · [Galaxy 音质设置][samsung-phone] |
| QQ 音乐 Super Sound / 银河音效 | PC 官方页面可核实全景环绕、超重低音、清澈人声、现场律动。银河平台还介绍按曲自适应和耳机、外放、车载方案 | 官方称环绕结合 ATF 与立体声扩展，现场结合人头录音与虚拟音响。按曲功能依赖曲库分析，现有客户端菜单还与平台和版本有关。[Super Sound][qq] · [银河音效][qq-studio] |
| 酷狗蝰蛇 | 3D 丽音、纯净人声、HiFi 现场、超重低音。官方另有耳机和车载专属音效 | 平台描述了按场景分析与处理。支持型号可被识别并显示专属调音，覆盖范围随设备而变。[旗舰音效][kugou] · [设备能力][kugou-device] |
| 网易云鲸云 | 官方历史专题列出婉约古风、迷幻电音、清澈人声、3D 环绕、超重低音、HiFi 电子管、LiveHouse 现场七项 | 七项来自 2018 年音画专题。当前音质说明另有用源分离制作并下发的 5.1 环绕音源。[鲸云专题][netease] · [环绕音源][netease-quality] |
| 雅马哈、Creative、Apple AirPods、Waves | 小音量补偿、音乐厅、耳机虚拟音箱和空间音频、设备与个人适配 | YPAO 随音量补偿频响，音乐厅模拟反射与混响。Creative 和 Waves 提供耳机外化或虚拟房间。AirPods 头部追踪使用兼容耳机和系统。[YPAO][yamaha-volume] · [音乐厅][yamaha-space] · [Super X-Fi][creative] · [AirPods][airpods] · [Waves Nx][waves-nx] |
| Spotify、JBL、THX/Razer | Spotify 音量标准化的响度档位，JBL Personi-Fi 个人听音调校，THX 音乐、电影、游戏空间预设 | 分别对照跨曲响度、听音测试和虚拟扬声器定位。JBL 和 THX 的功能范围随产品而变。[Spotify][spotify] · [JBL][jbl] · [THX][thx] |

覆盖范围以公开文档为准。Apple 的完整最新菜单、QQ 与酷狗的当前客户端全量预设及实际曲线，需要对应客户端和账户走查。这个方案使用公开可验证的能力作为参照。

## 重做后的模式和算法

首页按「日常」「场景」展示。曲风和设备适配各有自己的入口，避免一进页面就面对所有选项。用户可以在播放中选择一项，并用原声对照。下表是候选目录，最终上架取决于实际效果验收。

| 分批 | 预设 | 用户能听到的变化 | 实现 |
|---|---|---|---|
| 1 | 原声 | 用当前歌曲做对照 | 旁路听感模式。其他音频层有明确状态 |
| 1 | 动感、深低音 | 前者强调鼓点的轮廓，后者强调更低的下潜 | 两套目标分开设计。动感偏 80–140 Hz 和少量存在感。深低音偏 40–70 Hz 的低架，配中低频削减和峰值预留。用鼓与贝斯片段验证可区分性 |
| 1 | 柔和、明亮、低音减弱 | 分别减刺、提细节、减低频轰鸣 | 用少量宽频 PEQ 或搁架做宽缓曲线，采用 [W3C 双二阶滤波器公式][cookbook]。柔和控制整个高频倾斜，明亮强调存在感和空气感，低音减弱使用低架 |
| 1 | 清澈人声、播客与对白 | 前者让音乐中的人声更易辨，后者让说话响度更稳定 | 人声用上中频存在感、减中低频遮盖和有阈值的齿音衰减。对白用语音频带整形和温和压缩，立体声可试带限中央成分加权。使用中置乐器片段检查副作用，立体声与单声道都维持原输出声道数。[齿音检测参考][deesser] |
| 1 | 深夜、小音箱 | 小声也能听清且突然响声较少，或外放时减少低频糊成一团 | 深夜使用链路内单次双声道联动压缩、受限补偿和峰值保护。桌面可额外试基于应用音量的轻量频响变化。Android 需验证实际输出音量信息，系统音量百分比无法直接换算耳边声压。[ISO 226][iso] · [YPAO][yamaha-volume]。小音箱先削减难以重放的深低频，再试低频谐波可辨性。若谐波路线过关，再单独启用。[Waves 低频处理][maxxbass] |
| 1 | 流行、摇滚、电子、爵士、古典、原声乐器 | 按曲风快速选择 | 现有曲线作为候选，经宽缓 PEQ 和等响度试听重新筛选。曲风选择与日常模式互斥，相似度过高的条目合并 |
| 2 | 耳机前方、现场、音乐厅 | 声音更像来自耳机外，随后区分小型场地和更远的大厅 | 先用轻互馈评估耳机前方感，再用左右虚拟音箱到双耳的脉冲响应做卷积。场地模式加入测得或合成的早期反射及受控尾响，试听通过后分别上架。耳机场景依赖确认的双声道及输出设备。[FFmpeg 滤镜][ffmpeg] · [SADIE II 候选素材][sadie] |
| 2 | 设备推荐、听感向导、自动 | 换耳机后可恢复选择，或连听几次快速挑到合适模式 | 首先按可信设备路由记住用户选择，型号已确认时给对应建议。向导使用同一片段的随机等响度对照。按曲自适应另做，先离线验证判断稳定性和切歌行为，再接入自动选择 |
| 研究 | 电子管风格、低音量随动、低品质音源增强、带头动的空间模式 | 分别考察轻度谐波染色、低音量音色补偿、压缩素材听感和转头定位 | 为每类单立信号与试听验收。空间渲染所用素材逐件核对授权、采样率与归因要求。头部追踪需要实机兼容验证 |

## 双端改造与迁移

1. 把 `shared/audio/listening-effects.json` 升为有版本的模式目录。统一稳定 ID、显示次序、用途、必需能力、带单位的处理参数和回退 ID。共享测试向量规定两端可观察的频响、动态、通道和响度行为。应用仍通过各自的构建系统内置同一目录。
2. Android 在 Media3 `LiquidAudioProcessor` 的 PCM 路径接入新模式。把动态、人声和空间阶段从现有双声道处理器中拆成独立实现。状态更新在音频缓冲边界生效，跟踪 limiter 延迟，覆盖换歌、seek、格式变化及结束排空。Android 的 Off、System、Irisonic 模式以及歌曲过渡行为纳入回归。
3. Windows 在 Qt `AudioFxController` 和 libmpv 之间独立计划新滤镜链。使用现有 DLL 已验证可加载的滤镜做原型，用共享参数和输出约束校准。Qt 现在直接写 `af`，要录制切换波形检查重建空档、爆音与累计延迟。需要时验证原位控制或带时间对齐的过渡。FFmpeg `dialoguenhance` 会从立体声产生 3.0，试验时必须显式回混成双声道并测峰值及中置叠加，正式方案以听感和双端一致性决定。
4. 两端都使用互斥的一键模式。夜间压缩、齿音和其他同类动态处理在同一条链只安排一次。路由、采样率或声道不满足时，界面说明当前应用的回退模式。保留手动均衡、耳机补偿、ReplayGain、自定义曲线和导入导出到原入口。
5. 已保存的旧模式先保留实际声音和选择，只在当前用户仍选中它时展示旧模式入口。选择任一新模式后使用新版 ID。新用户从原声开始，未知或无法解析的旧 ID 回退原声。旧式「影院环绕」等名称在兼容界面说明实际处理。切回原声时，播放工具的开关仍可单独查看。
6. 落地拆为共享目录和样例、Android 播放链、Windows 播放链、双端界面四部分。共享契约明确后并行实现，整合后统一跑两端设备验收。先上线第一批已经通过验收的模式。耳机外化和空间模拟以条件满足的设备作为第二批。

## 验收

- 同一份素材在 Android 实际 PCM 处理器和 Windows 应用所用 libmpv 上渲染。测 44.1、48、96 kHz 与单声道、双声道，检查旁路、动态阈值与恢复、声道映射、峰值、EOF 尾部和二次切换。对照现有峰值保护，分别记录采样峰值和过采样真峰值。
- 使用 EBU SQAM 和有授权的真实音乐片段，包含男女人声、说话、重低音、鼓、原声乐器和宽立体声录音。用 BS.1770 测量同一片段的预设和原声，离线试听版本的响度差以 0.3 LU 内为目标，再随机对照，参考 BS.1116 控制条件。这个数值是本项目的试听校准目标。每种模式要在预定素材上达到自己的听感目标，并与最相近的模式做一次等响度比较。反复无法区分的预设合并，副作用超过收益的预设留在试验阶段。[SQAM][sqam] · [BS.1770][loudness] · [BS.1116][listening]
- 在耳机、手机外放和桌面音箱上录制实际切换。上线前检查无额外断声、可闻爆音和播放位置跳变，设备切换后模式状态明确。小音箱等必须在目标设备上听出指定收益的模式，以对应设备的试听为准。
- 当前探针使用 `apps/desktop-qt/build/Release/libmpv-2.dll` 与合成 48 kHz 立体声，在 `lavfi` 后接 `ebur128` 并读到 EOF。`equalizer`、`bass`、`acompressor`、`deesser`、`crossfeed`、`dialoguenhance`、`aecho`、`alimiter` 八项均通过加载和渲染。探针只确认滤镜可用，后续需要验证组合输出、安卓对应实现和真实听感。

[apple-eq]: https://support.apple.com/guide/music/adjust-the-sound-quality-museb684a3de/mac
[apple-menu]: https://iphone-tricks.com/tutorial/10145-music-equalizer-enable-on-iphone
[apple-atmos]: https://support.apple.com/guide/music/play-spatial-audio-mus877f146ac/mac
[sony]: https://support.sony.jp/electronics/support/articles/00364097
[sony-find]: https://helpguide.sony.net/mdr/hpc/v1/en/contents/TP1001274108.html
[sony-dsee]: https://www.sony.com/electronics/support/articles/00230269
[samsung-buds]: https://r1.community.samsung.com/t5/wearables/tweaking-your-buds-is-as-easy-as-1-2-3/td-p/24652063
[samsung-phone]: https://www.samsung.com/us/support/answer/ANS10002953/
[qq]: https://y.qq.com/vip/voice_intro/index.html
[qq-studio]: https://y.qq.com/tme_studio/index.html
[kugou]: https://ksyx.kugou.com/
[kugou-device]: https://ksyx.kugou.com/team.html
[netease]: https://music.163.com/playlist?id=2562403043
[netease-quality]: https://music.163.com/g/st-vip-audio-quality?nm_style=sbt&quality=sky
[yamaha-volume]: https://manual.yamaha.com/av/20/rxa2a/en-US/3837514251.html
[yamaha-space]: https://manual.yamaha.com/av/17/rxa770/en/pages/c4_sf3_ss1.html
[creative]: https://www.creative.com/sxfitech/technology/
[airpods]: https://support.apple.com/guide/airpods/control-spatial-audio-and-head-tracking-dev00eb7e0a3/web
[waves-nx]: https://www.waves.com/plugins/nx
[spotify]: https://support.spotify.com/us/article/volume-normalization/
[jbl]: https://support.jbl.com/howto/personi-fi-2-0-us/000040242.html
[thx]: https://www.thx.com/razer/
[cookbook]: https://www.w3.org/TR/audio-eq-cookbook/
[deesser]: https://www.fabfilter.com/help/pro-ds/using/basiccontrols
[iso]: https://www.iso.org/standard/83117.html
[maxxbass]: https://assets.wavescdn.com/pdf/plugins/maxxbass.pdf
[ffmpeg]: https://ffmpeg.org/ffmpeg-filters.html
[sadie]: https://www.york.ac.uk/sadie-project/database.html
[sqam]: https://tech.ebu.ch/publications/sqamcd/
[loudness]: https://www.itu.int/rec/R-REC-BS.1770-5-202311-I/en
[listening]: https://www.itu.int/dms_pubrec/itu-r/rec/bs/R-REC-BS.1116-2-201406-S!!PDF-E.pdf
