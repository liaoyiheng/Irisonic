#pragma once

#ifdef _WIN32
#ifndef IRISONIC_WIN_UPDATE_NATIVE_ONLY
#include <QByteArray>
#include <QString>

namespace irisonic::winUpdate {
bool canApplyInPlace(const QString& installedExe);
bool verifyInstaller(const QString& absolutePath, const QByteArray& rawSha256, qint64 expectedSize);
} // namespace irisonic::winUpdate
#endif

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <utility>

namespace irisonic::winUpdate::native {
using Sha256 = std::array<unsigned char, 32>;
inline constexpr auto kAppName = L"irisonic_qt.exe";
inline constexpr auto kHelperName = L"irisonic-update-helper.exe";

class Handle {
public:
  explicit Handle(HANDLE value = nullptr) : value_(value == INVALID_HANDLE_VALUE ? nullptr : value) {}
  ~Handle() { if (value_) CloseHandle(value_); }
  Handle(Handle&& other) noexcept : value_(std::exchange(other.value_, nullptr)) {}
  Handle& operator=(Handle&&) = delete;
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
  explicit operator bool() const { return value_ != nullptr; }
  HANDLE get() const { return value_; }
private:
  HANDLE value_;
};

struct LockedFile {
  Handle handle;
  std::wstring path;
};

struct Installation {
  std::wstring executable;
  std::wstring directory;
  std::wstring version;
};

std::optional<Sha256> parseSha256(std::string_view hex);
std::optional<LockedFile> lockFile(std::wstring_view path);
std::wstring directoryOf(std::wstring_view path);
std::optional<Installation> currentUserInstallation(std::wstring_view executable);
bool installerMatchesManifest(const LockedFile& file, const Sha256& expectedHash, std::int64_t expectedSize);
bool isNewerIrisonicSetup(const LockedFile& file, std::wstring_view installedVersion);
} // namespace irisonic::winUpdate::native
#endif
