# Pinned libmpv for Irisonic Qt (Windows x64)

Use the `libmpv-2.dll` from the [shinchiro/mpv-winbuild-cmake release 20261111](https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261111). This build provides the FFmpeg `lavfi` audio filters used by Irisonic.

| File | SHA-256 |
| --- | --- |
| `mpv-dev-x86_64-20261111-git-bcde6b93cc.7z` | `273c079b11ea5575822f972756f4c9a71149a5c10130353abeb8586738938452` |
| Extracted `libmpv-2.dll` | `88504ee5560942a955405e99dfb5971368e4cf851321f36565bf2a667271db1b` |

The workstation cache is `D:\Dev\Caches\tool-downloads\libmpv`. Verify the archive before extracting it, then pass the extracted DLL to CMake with `-DIRISONIC_LIBMPV_DLL:FILEPATH=<absolute path to libmpv-2.dll>`. CMake verifies the DLL hash and copies it next to the executable at build time.

To build and package with the existing workstation cache, run from the repository root in PowerShell:

```powershell
.\apps\desktop-qt\packaging\package-windows.ps1 -LibmpvDll 'D:\Dev\Caches\tool-downloads\libmpv\20261111\libmpv-2.dll'
```
