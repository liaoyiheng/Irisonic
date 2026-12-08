# Bundled `libmpv-2.dll` (Windows x64)

- Upstream build: `shinchiro/mpv-winbuild-cmake` release `20261111`
- Archive: `mpv-dev-x86_64-20261111-git-bcde6b93cc.7z`
  - SHA-256: `273C079B11EA5575822F972756F4C9A71149A5C10130353ABEB8586738938452`
- Extracted binary: `libmpv-2.dll`
  - SHA-256: `88504EE5560942A955405E99DFB5971368E4CF851321F36565BF2A667271DB1B`
- Why not `media_kit_libs_windows_audio 1.0.9`: its 2023-09-24 audio-only `libmpv-2.dll` strips FFmpeg `lavfi` audio filters (`volume`, `equalizer`, `extrastereo`, `crossfeed`, `alimiter`).
- Local cache path on dev workstation: `D:\Dev\Caches\tool-downloads\libmpv\`
