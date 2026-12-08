cmake_minimum_required(VERSION 3.22)
project(irisonic_qt VERSION 0.2.0 LANGUAGES C CXX)

set(IRISONIC_VERSION_PRERELEASE "beta.4" CACHE STRING "Optional prerelease suffix, e.g. beta.1")
set(IRISONIC_VERSION_BUILD 4 CACHE STRING "Numeric 4th Windows file version component")
if(IRISONIC_VERSION_PRERELEASE)
  set(IRISONIC_APP_VERSION "${PROJECT_VERSION}-${IRISONIC_VERSION_PRERELEASE}")
else()
  set(IRISONIC_APP_VERSION "${PROJECT_VERSION}")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(IRISONIC_CONSOLE "Attach a Windows console window for debugging" OFF)

set(IRISONIC_LIBMPV_DLL "" CACHE FILEPATH "Path to the pinned Windows x64 libmpv-2.dll (release 20261111)")
if(NOT EXISTS "${IRISONIC_LIBMPV_DLL}" OR IS_DIRECTORY "${IRISONIC_LIBMPV_DLL}")
  message(FATAL_ERROR "Set IRISONIC_LIBMPV_DLL to the extracted libmpv-2.dll. See third_party/libmpv/README.md.")
endif()
file(SHA256 "${IRISONIC_LIBMPV_DLL}" IRISONIC_LIBMPV_SHA256)
if(NOT IRISONIC_LIBMPV_SHA256 STREQUAL "88504ee5560942a955405e99dfb5971368e4cf851321f36565bf2a667271db1b")
  message(FATAL_ERROR "IRISONIC_LIBMPV_DLL SHA-256 mismatch (${IRISONIC_LIBMPV_SHA256}). See third_party/libmpv/README.md.")
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickControls2 Network WebSockets Svg ShaderTools Widgets)
qt_standard_project_setup(REQUIRES 6.8)

# ---------------------------------------------------------------------------
# Reused QuickJS-NG static library (C11)
# ---------------------------------------------------------------------------
set(QUICKJS_NG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs-ng")

add_library(quickjs_ng STATIC
  "${QUICKJS_NG_DIR}/cutils.c"
  "${QUICKJS_NG_DIR}/dtoa.c"
  "${QUICKJS_NG_DIR}/libregexp.c"
  "${QUICKJS_NG_DIR}/libunicode.c"
  "${QUICKJS_NG_DIR}/quickjs.c"
)

set_target_properties(quickjs_ng PROPERTIES
  C_STANDARD 11
  C_STANDARD_REQUIRED ON
  C_EXTENSIONS ON
)

target_include_directories(quickjs_ng PUBLIC
  "${QUICKJS_NG_DIR}"
)

target_compile_definitions(quickjs_ng PRIVATE
  _GNU_SOURCE
  WIN32_LEAN_AND_MEAN
  _WIN32_WINNT=0x0601
)

if(MSVC)
  target_compile_options(quickjs_ng PRIVATE
    /experimental:c11atomics
    /W3
    /wd4018
    /wd4061
    /wd4100
    /wd4200
    /wd4242
    /wd4244
    /wd4245
    /wd4267
    /wd4388
    /wd4389
    /wd4456
    /wd4457
    /wd4710
    /wd4711
    /wd4820
    /wd4996
    /wd5045
  )
endif()

# ---------------------------------------------------------------------------
# Main Qt 6 executable (Q1 core + Q2 services/controller)
# ---------------------------------------------------------------------------
set(IRISONIC_ASSET_DIR "${CMAKE_CURRENT_SOURCE_DIR}/assets")
set(IRISONIC_APP_ICO_RC "${IRISONIC_ASSET_DIR}/irisonic.ico")
configure_file(
  "${CMAKE_CURRENT_SOURCE_DIR}/resources/irisonic.rc.in"
  "${CMAKE_CURRENT_BINARY_DIR}/irisonic.rc"
  @ONLY
)

qt_add_executable(irisonic_qt
  "${CMAKE_CURRENT_BINARY_DIR}/irisonic.rc"
  src/main.cpp
  src/core/RenderCapability.h
  src/core/RenderCapability.cpp
  src/core/UpdateService.h
  src/core/UpdateService.cpp
  src/core/HostCrypto.h
  src/core/HostCrypto.cpp
  src/core/MusicModels.h
  src/core/MusicModels.cpp
  src/core/LyricParser.h
  src/core/LyricParser.cpp
  src/core/CoverImageProvider.h
  src/core/CoverImageProvider.cpp
  src/core/MpvAudioEngine.h
  src/core/MpvAudioEngine.cpp
  src/core/AudioFxController.h
  src/core/AudioFxController.cpp
  src/core/LocalLoudnessAnalyzer.h
  src/core/LocalLoudnessAnalyzer.cpp
  src/core/LocalLoudnessCache.h
  src/core/LocalLoudnessCache.cpp
  src/core/PlaybackLoudness.h
  src/core/PlaybackLoudness.cpp
  src/core/QjsWorker.h
  src/core/QjsWorker.cpp
  src/core/MusicSdkService.h
  src/core/MusicSdkService.cpp
  src/core/CatalogService.h
  src/core/CatalogService.cpp
  src/core/LibraryStore.h
  src/core/LibraryStore.cpp
  src/core/PlaybackSessionStore.h
  src/core/PlaybackSessionStore.cpp
  src/core/UserApiService.h
  src/core/UserApiService.cpp
  src/core/TrackPlaybackResolver.h
  src/core/TrackPlaybackResolver.cpp
  src/core/MediaCacheDownloadService.h
  src/core/MediaCacheDownloadService.cpp
  src/core/CloudModels.h
  src/core/CloudApiClient.h
  src/core/CloudApiClient.cpp
  src/core/CloudService.h
  src/core/CloudService.cpp
  src/core/CloudServiceSyncShare.cpp
  src/platform/WinFramelessHelper.h
  src/platform/WinFramelessHelper.cpp
  src/platform/WinSingleInstance.h
  src/platform/WinSingleInstance.cpp
  src/platform/WinUpdateTrust.h
  src/platform/WinUpdateTrust.cpp
  src/app/AppController.h
  src/app/AppController.cpp
  src/app/BrowseController.h
  src/app/BrowseController.cpp
  src/app/BrowseControllerDetail.cpp
)

if(NOT IRISONIC_CONSOLE)
  set_target_properties(irisonic_qt PROPERTIES WIN32_EXECUTABLE TRUE)
endif()

target_include_directories(irisonic_qt PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

target_compile_definitions(irisonic_qt PRIVATE
  WIN32_LEAN_AND_MEAN
  NOMINMAX
  _WIN32_WINNT=0x0A00
  IRISONIC_APP_VERSION="${IRISONIC_APP_VERSION}"
)

if(MSVC)
  target_compile_options(irisonic_qt PRIVATE
    /utf-8
    /W4
    /permissive-
  )
endif()

# ---------------------------------------------------------------------------
# QML module (URI: Irisonic, owned by Q3)
# ---------------------------------------------------------------------------
file(GLOB_RECURSE IRISONIC_QML_FILES CONFIGURE_DEPENDS
  RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}"
  "qml/*.qml"
)

set_source_files_properties(
  qml/theme/Theme.qml
  qml/theme/Motion.qml
  PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE
)

set(IRISONIC_AUDIO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../shared/audio")
qt_add_resources(irisonic_qt audio_presets
  PREFIX "/irisonic/audio" BASE "${IRISONIC_AUDIO_DIR}"
  FILES "${IRISONIC_AUDIO_DIR}/presets.json" "${IRISONIC_AUDIO_DIR}/listening-effects.json")

qt_add_qml_module(irisonic_qt
  URI Irisonic
  VERSION 1.0
  QML_FILES ${IRISONIC_QML_FILES}
)

qt_add_shaders(irisonic_qt "irisonic_shaders"
  PREFIX "/shaders"
  BASE "shaders"
  FILES
    "shaders/rounded_image.frag"
)

# ---------------------------------------------------------------------------
# Dependencies
# ---------------------------------------------------------------------------
target_link_libraries(irisonic_qt PRIVATE
  Qt6::Quick
  Qt6::QuickControls2
  Qt6::Widgets
  Qt6::Network
  Qt6::WebSockets
  Qt6::Svg
  quickjs_ng
  bcrypt
  crypt32
  dxgi
  dwmapi
  gdi32
  shell32
  advapi32
  version
)

add_executable(irisonic-update-helper WIN32
  src/platform/WinUpdateHelper.cpp
  src/platform/WinUpdateTrust.cpp
)
target_compile_definitions(irisonic-update-helper PRIVATE
  WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE _WIN32_WINNT=0x0A00
  IRISONIC_WIN_UPDATE_NATIVE_ONLY
)
if(MSVC)
  target_compile_options(irisonic-update-helper PRIVATE /utf-8 /W4 /permissive-)
  target_link_options(irisonic-update-helper PRIVATE /DEPENDENTLOADFLAG:0x800)
  set_property(TARGET irisonic-update-helper PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
endif()
target_link_libraries(irisonic-update-helper PRIVATE bcrypt advapi32 version shell32 user32)
add_dependencies(irisonic_qt irisonic-update-helper)

option(IRISONIC_BUILD_TESTS "Build focused Irisonic desktop tests" OFF)
if(IRISONIC_BUILD_TESTS)
  enable_testing()
  add_executable(irisonic_autoeq_test src/core/AutoEqProfileTest.cpp)
  target_compile_features(irisonic_autoeq_test PRIVATE cxx_std_20)
  target_link_libraries(irisonic_autoeq_test PRIVATE Qt6::Core)
  add_test(NAME irisonic_autoeq_profile COMMAND irisonic_autoeq_test)

  add_executable(irisonic_portable_eq_test src/core/PortableEqPresetTest.cpp)
  target_compile_features(irisonic_portable_eq_test PRIVATE cxx_std_20)
  target_link_libraries(irisonic_portable_eq_test PRIVATE Qt6::Core)
  add_test(NAME irisonic_portable_eq_preset COMMAND irisonic_portable_eq_test)

  add_executable(irisonic_replay_gain_test src/core/ReplayGainPlanTest.cpp)
  target_compile_features(irisonic_replay_gain_test PRIVATE cxx_std_20)
  add_test(NAME irisonic_replay_gain_plan COMMAND irisonic_replay_gain_test)

  add_executable(irisonic_loudness_analyzer_test
    src/core/LocalLoudnessAnalyzer.cpp src/core/LocalLoudnessAnalyzerTest.cpp)
  target_compile_features(irisonic_loudness_analyzer_test PRIVATE cxx_std_20)
  target_include_directories(irisonic_loudness_analyzer_test PRIVATE src)
  target_link_libraries(irisonic_loudness_analyzer_test PRIVATE Qt6::Core)
  add_test(NAME irisonic_local_loudness COMMAND irisonic_loudness_analyzer_test)

  add_executable(irisonic_loudness_cache_test
    src/core/LocalLoudnessCache.h src/core/LocalLoudnessCache.cpp src/core/LocalLoudnessCacheTest.cpp)
  target_compile_features(irisonic_loudness_cache_test PRIVATE cxx_std_20)
  target_compile_definitions(irisonic_loudness_cache_test PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
  target_link_libraries(irisonic_loudness_cache_test PRIVATE Qt6::Core)
  add_test(NAME irisonic_local_loudness_cache COMMAND irisonic_loudness_cache_test)
  add_custom_command(TARGET irisonic_loudness_analyzer_test POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "${IRISONIC_LIBMPV_DLL}"
      "$<TARGET_FILE_DIR:irisonic_loudness_analyzer_test>/libmpv-2.dll" VERBATIM)
endif()

# ---------------------------------------------------------------------------
# Post-build runtime asset copies (libmpv DLL, SDK JS bundles, icons)
# ---------------------------------------------------------------------------
set(IRISONIC_SCRIPT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/main/assets/script")
set(IRISONIC_SDK_BUNDLE "${IRISONIC_SCRIPT_DIR}/music-sdk-bundle.js")
set(IRISONIC_USER_PRELOAD "${IRISONIC_SCRIPT_DIR}/user-api-preload.js")
set(IRISONIC_BRAND_DARK_PNG "${IRISONIC_ASSET_DIR}/brand_icon_dark_256.png")
set(IRISONIC_BRAND_LIGHT_PNG "${IRISONIC_ASSET_DIR}/brand_icon_light_256.png")

# Refresh the post-build copies when a runtime asset changes without a source edit.
set_property(TARGET irisonic_qt APPEND PROPERTY LINK_DEPENDS
  "${IRISONIC_LIBMPV_DLL}"
  "${IRISONIC_SDK_BUNDLE}"
  "${IRISONIC_USER_PRELOAD}"
  "${IRISONIC_APP_ICO_RC}"
  "${IRISONIC_BRAND_DARK_PNG}"
  "${IRISONIC_BRAND_LIGHT_PNG}"
)

add_custom_command(TARGET irisonic_qt POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:irisonic_qt>/assets/sdk"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_LIBMPV_DLL}"
    "$<TARGET_FILE_DIR:irisonic_qt>/libmpv-2.dll"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_SDK_BUNDLE}"
    "$<TARGET_FILE_DIR:irisonic_qt>/assets/sdk/music-sdk-bundle.js"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_USER_PRELOAD}"
    "$<TARGET_FILE_DIR:irisonic_qt>/assets/sdk/user-api-preload.js"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_APP_ICO_RC}"
    "$<TARGET_FILE_DIR:irisonic_qt>/assets/irisonic.ico"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_BRAND_DARK_PNG}"
    "$<TARGET_FILE_DIR:irisonic_qt>/assets/brand_icon_dark_256.png"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${IRISONIC_BRAND_LIGHT_PNG}"
    "$<TARGET_FILE_DIR:irisonic_qt>/assets/brand_icon_light_256.png"
  COMMENT "Copying Irisonic runtime DLL and assets to output directory"
  VERBATIM
)
