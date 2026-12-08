# Irisonic

原生多端音乐播放器仓库，当前包含纯 Kotlin + Jetpack Compose 的 Android 客户端，并预留 Windows 桌面端及跨端共享音源 SDK 目录。

## 仓库结构

```text
.
├── apps/
│   ├── android/                   # Android 原生客户端（Kotlin + Jetpack Compose + Media3）
│   └── desktop/                   # Windows 桌面端（预留，技术栈待定）
├── shared/
│   └── music-sdk/                 # 跨端共享 JS 音源 SDK 源码与 esbuild 打包器
├── docs/
│   └── IOS26_APPLE_MUSIC_SPEC.md  # 设计与交互规范
├── dist/                          # 本地发版产物目录（Git 忽略）
└── .github/workflows/             # Android 构建与截图测试 CI
```

## 快速构建

### Android 客户端

```bash
cd apps/android
./gradlew :app:testDebugUnitTest
./gradlew :app:assembleRelease
```

- 应用包名：`app.irisonic.player`
- 最低支持：Android 7.0（API 24+）；Android 13+（API 33+）支持 AGSL 封面流体背景与完整液态玻璃动效。

### 共享音源 SDK 打包

修改 `shared/music-sdk/` 下的 SDK 源码后，先重新生成 bundle 并运行回归测试，再构建客户端。

```bash
cd shared/music-sdk
npm install
npm run build
node --test
```

Android 将生成的 `apps/android/app/src/main/assets/script/music-sdk-bundle.js` 打进 APK。Windows Qt 从同一路径将 bundle 复制到 `assets/sdk/`。歌单详情的请求、回退和曲目解析都在共享 SDK 中维护。

## 开源许可

本项目遵循 [Apache License 2.0](LICENSE)。音源 SDK 部分衍生自开源项目 [lyswhut/lx-music-mobile](https://github.com/lyswhut/lx-music-mobile)。
