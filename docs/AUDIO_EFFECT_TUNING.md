# 听感预设调校与验证

Android 和 Windows 使用同一个 [预设目录](../shared/audio/listening-effects.json)。13 项包含一个原声旁路和 12 个处理预设。处理由固定十段 EQ、双声道宽度或两者组合完成。手动 EQ、耳机补偿和播放工具独立生效。

## 每项的设计依据和测量

下表的频率与增益是 Irisonic 的设计参数。滤波器叠加后的实际输出包含前级余量和峰值保护。响度栏记录三种 48 kHz 合成参考信号中，相对原声最大的衰减量，数值越低越接近原声。每种信号分别采用宽带、人声偏重和低频偏重的能量分布。测试关闭手动 EQ、ReplayGain 和夜间压缩。

| 预设 | 处理与依据 | Android 当前最大落差 | Windows 前 → 后 |
|---|---|---:|---:|
| 原声 | 听感层旁路，平直 EQ，宽度 1.00，作为测量基准 | 0.00 LU | 0.0 → 0.0 LU |
| 悦耳人声 | 500 Hz +0.9 dB，4–16 kHz 轻削，强调人声厚度。[频段参考][1] · [人声 EQ][2] | 1.25 LU | 4.9 → 2.2 LU |
| 清澈人声 | 125–500 Hz 轻削，2 kHz +1.2 dB，突出上中频。[频段参考][1] · [人声 EQ][2] | 1.81 LU | 5.7 → 2.9 LU |
| 柔化齿音 | 8 kHz −2.2 dB，邻近频段轻削，固定 EQ 作用于全混音。[频段参考][1] · [动态齿音处理参考][3] | 0.60 LU | 1.8 → 1.6 LU |
| 超重低音 | 62 Hz +1.2 dB，250 Hz −2.6 dB，突出深低音相对中低频的层次。[频段参考][1] | 1.97 LU | 6.1 → 3.0 LU |
| 黑胶暖声 | 125 Hz +0.8 dB，2–16 kHz 整体轻削，呈现偏暖的音色。[频段参考][1] · [滤波器公式][4] | 1.46 LU | 4.7 → 2.4 LU |
| 收紧低频 | 31–250 Hz 分段衰减，62 Hz 衰减最多，适用于低频偏重的输出。[频段参考][1] · [扬声器校准][5] | 1.20 LU | 2.2 → 2.2 LU |
| 明亮通透 | 8 kHz +1.2 dB，125–500 Hz 轻削，拉开高频与中低频。[频段参考][1] · [人声 EQ][2] | 1.49 LU | 4.1 → 2.5 LU |
| 小音箱清晰度 | 31–125 Hz 衰减，2 kHz +0.6 dB，实际声学表现随扬声器而异。[频段参考][1] · [扬声器校准][5] | 1.76 LU | 4.1 → 2.8 LU |
| 宽声场 | 双声道侧信号乘 1.16，并预留峰值余量。[双声道滤镜][6] | 1.14 LU | 2.1 → 2.1 LU |
| 现场感 | 4 kHz +0.8 dB，低中频轻削，侧声道乘 1.07。[频段参考][1] · [双声道滤镜][6] | 1.49 LU | 5.0 → 2.5 LU |
| 聚焦声像 | 双声道侧信号乘 0.84，缩小左右差分。[双声道滤镜][6] | 0.40 LU | 1.4 → 1.4 LU |
| 舒展器乐 | 250–500 Hz 轻削，侧声道乘 1.09。[频段参考][1] · [双声道滤镜][6] | 1.41 LU | 3.3 → 2.4 LU |

上一轮校准修改了 9 项曲线，原声、收紧低频、宽声场、聚焦声像的参数沿用原值。公开资料支持频段选择、滤波公式和测量方法。具体增益与宽度由 Irisonic 选定，并用输出信号验收。Windows 数据由随应用使用的 libmpv 对同构滤镜链离线渲染得到，带现有的 1 dB 额外前级峰值余量。Android 数据来自实际 PCM 处理器和 BS.1770 响度计。两端输出针对合成参考信号的响度验收上限分别为 2.2 LU 与 3.2 LU。这两个数字是本项目的回归预算。

## 常用功能覆盖

| 功能 | 参考 | Irisonic 范围 |
|---|---|---|
| 图示 EQ、预设、按曲响度一致 | [Spotify EQ][7]、[Spotify 音量标准化][8]、[Apple Sound Check][9] | 双端图示 EQ、参数 EQ、ReplayGain 曲目或专辑模式。缺标签时可测完整本地文件，覆盖范围随音源与格式而异 |
| 参数 EQ、前级、限幅、按设备配置 | [Poweramp][10]、[AutoEq][11] | 双端支持前级、链路峰值保护及导入 AutoEq 耳机补偿。输出设备自动切换配置仍缺 |
| 双声道宽度、夜间动态处理 | [FFmpeg 音频滤镜][6] | 双端支持宽度与夜间压缩。动态齿音处理、独立左右平衡和单声道工具仍缺 |
| 歌曲衔接、Dolby Atmos、扩展 DSP | [Apple Music 播放设置][12]、[foobar2000][13] | Android 有歌曲交叉淡化。Windows 歌曲交叉淡化、双端无缝衔接验收、Dolby Atmos、互馈和卷积仍待单独实现或验证 |

## 听感验收

用有授权的音乐、人声和乐器素材。可参考 [EBU SQAM][14] 的选材。先按同一片段输出测量响度并做电平匹配，再随机比较原声与预设。分别用耳机、手机扬声器和桌面音箱，记录浑浊、齿音、声像、低频可辨性和切换瞬间的听感。使用 [ITU-R BS.1770][15] 测量响度，参考 [ITU-R BS.1116][16] 控制试听条件。当前已完成台架测量，真实音乐和多设备主观试听仍待执行。

[1]: https://www.fabfilter.com/learn/equalization/frequency-range-characteristics
[2]: https://www.soundonsound.com/techniques/how-make-your-vocals-twice-good-part-2
[3]: https://www.fabfilter.com/help/pro-ds/using/basiccontrols
[4]: https://www.w3.org/TR/audio-eq-cookbook/
[5]: https://www.genelec.com/studio-monitor-calibration
[6]: https://ffmpeg.org/ffmpeg-filters.html#extrastereo
[7]: https://support.spotify.com/us/article/equalizer/
[8]: https://support.spotify.com/us/article/volume-normalization/
[9]: https://support.apple.com/en-us/109331
[10]: https://www.powerampapp.com/
[11]: https://autoeq.app/
[12]: https://support.apple.com/guide/music/playback-settings-musdf855a1b/mac
[13]: https://www.foobar2000.org/components/
[14]: https://tech.ebu.ch/publications/sqamcd/
[15]: https://www.itu.int/rec/R-REC-BS.1770-5-202311-I/en
[16]: https://www.itu.int/rec/R-REC-BS.1116-3-201502-I/en
