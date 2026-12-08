#include "WinUpdateTrust.h"

#ifdef _WIN32
#include <bcrypt.h>

#include <algorithm>
#include <vector>

namespace irisonic::winUpdate::native {
namespace {
constexpr auto kUninstall = L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\"
    L"{7B4E2D9C-4A31-4E9B-8C55-91F2E6D0A3B7}_is1";
constexpr std::array<REGSAM, 2> kRegistryViews{KEY_WOW64_64KEY, KEY_WOW64_32KEY};
constexpr std::int64_t kMaxInstallerSize = 1024LL * 1024 * 1024;

bool isLocalDosPath(std::wstring_view path) {
  if (path.size() < 4 || path[1] != L':' || (path[2] != L'\\' && path[2] != L'/') ||
      path.find_first_of(L"\":", 2) != path.npos || path.find(L'\0') != path.npos) return false;
  const wchar_t root[] = {path[0], L':', L'\\', L'\0'};
  return GetDriveTypeW(root) == DRIVE_FIXED;
}

std::wstring finalDosPath(HANDLE file) {
  std::wstring full(32768, L'\0');
  const DWORD length = GetFinalPathNameByHandleW(file, full.data(), static_cast<DWORD>(full.size()),
                                                  FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
  if (length >= full.size() || length <= 4 || full.compare(0, 4, L"\\\\?\\") != 0) return {};
  full.resize(length);
  full.erase(0, 4);
  return isLocalDosPath(full) ? full : std::wstring{};
}

std::optional<std::wstring> readRegistryString(HKEY root, REGSAM view, LPCWSTR value) {
  std::array<wchar_t, 32768> buffer{};
  DWORD bytes = sizeof(buffer);
  const DWORD flags = RRF_RT_REG_SZ | (view == KEY_WOW64_64KEY ? RRF_SUBKEY_WOW6464KEY : RRF_SUBKEY_WOW6432KEY);
  if (RegGetValueW(root, kUninstall, value, flags, nullptr, buffer.data(), &bytes) != ERROR_SUCCESS ||
      bytes <= sizeof(wchar_t) || bytes % sizeof(wchar_t) || buffer[bytes / sizeof(wchar_t) - 1] != L'\0') {
    return std::nullopt;
  }
  std::wstring result(buffer.data(), bytes / sizeof(wchar_t) - 1);
  if (result.find(L'\0') != result.npos) return std::nullopt;
  return result;
}

LSTATUS checkRegistration(HKEY root, REGSAM view) {
  HKEY key{};
  const LSTATUS status = RegOpenKeyExW(root, kUninstall, 0, KEY_QUERY_VALUE | view, &key);
  if (status == ERROR_SUCCESS) RegCloseKey(key);
  return status;
}

bool absent(LSTATUS status) { return status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND; }

std::optional<Installation> readInstallation(REGSAM view) {
  const auto location = readRegistryString(HKEY_CURRENT_USER, view, L"InstallLocation");
  const auto version = readRegistryString(HKEY_CURRENT_USER, view, L"DisplayVersion");
  if (!location || !version) return std::nullopt;
  const auto app = lockFile(*location + L"\\" + kAppName);
  if (!app || app->path.substr(app->path.find_last_of(L'\\') + 1) != kAppName) return std::nullopt;
  const auto directory = directoryOf(app->path);
  if (directory.size() <= 3) return std::nullopt; // Do not auto-apply to a drive root.
  return Installation{app->path, directory, *version};
}

bool bytesMatch(HANDLE file, const Sha256& expectedHash, std::int64_t expectedSize) {
  LARGE_INTEGER size{};
  if (expectedSize <= 0 || expectedSize > kMaxInstallerSize || !GetFileSizeEx(file, &size) ||
      size.QuadPart != expectedSize || !SetFilePointerEx(file, {}, nullptr, FILE_BEGIN)) return false;

  struct Hasher {
    BCRYPT_ALG_HANDLE algorithm{};
    BCRYPT_HASH_HANDLE hash{};
    ~Hasher() {
      if (hash) BCryptDestroyHash(hash);
      if (algorithm) BCryptCloseAlgorithmProvider(algorithm, 0);
    }
  } hasher;
  if (BCryptOpenAlgorithmProvider(&hasher.algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) < 0 ||
      BCryptCreateHash(hasher.algorithm, &hasher.hash, nullptr, 0, nullptr, 0, 0) < 0) return false;

  std::array<unsigned char, 64 * 1024> buffer;
  std::int64_t remaining = expectedSize;
  while (remaining > 0) {
    DWORD bytes = 0;
    const auto toRead = static_cast<DWORD>(std::min<std::int64_t>(remaining, buffer.size()));
    if (!ReadFile(file, buffer.data(), toRead, &bytes, nullptr) || bytes == 0 ||
        BCryptHashData(hasher.hash, buffer.data(), bytes, 0) < 0) return false;
    remaining -= bytes;
  }
  Sha256 hash{};
  return BCryptFinishHash(hasher.hash, hash.data(), static_cast<ULONG>(hash.size()), 0) >= 0 &&
         hash == expectedHash && SetFilePointerEx(file, {}, nullptr, FILE_BEGIN);
}

bool digits(std::wstring_view text) {
  return !text.empty() && std::all_of(text.begin(), text.end(), [](wchar_t c) { return c >= L'0' && c <= L'9'; });
}

std::vector<std::wstring_view> split(std::wstring_view text, wchar_t separator) {
  std::vector<std::wstring_view> parts;
  for (auto pos = text.find(separator); pos != text.npos; pos = text.find(separator)) {
    parts.push_back(text.substr(0, pos));
    text.remove_prefix(pos + 1);
  }
  parts.push_back(text);
  return parts;
}

bool identifiers(std::wstring_view value, bool prerelease) {
  for (const auto id : split(value, L'.')) {
    if (id.empty() || (prerelease && digits(id) && id.size() > 1 && id.front() == L'0')) return false;
    if (id.find_first_not_of(L"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-") != id.npos) return false;
  }
  return true;
}

struct SemVer {
  std::vector<std::wstring_view> core;
  std::vector<std::wstring_view> pre;
};

std::optional<SemVer> parseSemVer(std::wstring_view text) {
  if (text.empty() || text.size() > 128) return std::nullopt;
  if (text.front() == L'v' || text.front() == L'V') text.remove_prefix(1);
  if (const auto plus = text.find(L'+'); plus != text.npos) {
    if (!identifiers(text.substr(plus + 1), false)) return std::nullopt;
    text = text.substr(0, plus);
  }
  SemVer version;
  const auto dash = text.find(L'-');
  if (dash != text.npos) {
    const auto pre = text.substr(dash + 1);
    if (!identifiers(pre, true)) return std::nullopt;
    version.pre = split(pre, L'.');
  }
  version.core = split(text.substr(0, dash), L'.');
  if (version.core.size() != 3) return std::nullopt;
  for (auto id : version.core) {
    if (!digits(id) || (id.size() > 1 && id.front() == L'0')) return std::nullopt;
  }
  return version;
}

int numericCompare(std::wstring_view left, std::wstring_view right) {
  if (left.size() != right.size()) return left.size() > right.size() ? 1 : -1;
  return left.compare(right);
}

bool newer(const SemVer& next, const SemVer& current) {
  for (size_t i = 0; i < 3; ++i) {
    if (const int order = numericCompare(next.core[i], current.core[i]); order != 0) return order > 0;
  }
  if (next.pre.empty() != current.pre.empty()) return next.pre.empty();
  for (size_t i = 0; i < std::min(next.pre.size(), current.pre.size()); ++i) {
    const auto left = next.pre[i];
    const auto right = current.pre[i];
    if (left == right) continue;
    if (digits(left) != digits(right)) return !digits(left);
    return (digits(left) ? numericCompare(left, right) : left.compare(right)) > 0;
  }
  return next.pre.size() > current.pre.size();
}

std::wstring_view versionString(const std::vector<unsigned char>& data, WORD language, WORD codePage,
                                const wchar_t* name) {
  wchar_t key[96];
  if (swprintf_s(key, L"\\StringFileInfo\\%04x%04x\\%ls", static_cast<unsigned>(language),
                 static_cast<unsigned>(codePage), name) < 0) return {};
  void* value = nullptr;
  UINT size = 0;
  if (!VerQueryValueW(data.data(), key, &value, &size) || size == 0) return {};
  std::wstring_view text(static_cast<const wchar_t*>(value), size - 1);
  // Inno pads these PE resource fields with spaces for compile-time substitution.
  const auto last = text.find_last_not_of(L' ');
  return last == text.npos ? std::wstring_view{} : text.substr(0, last + 1);
}
} // namespace

std::optional<Sha256> parseSha256(std::string_view hex) {
  Sha256 output{};
  if (hex.size() != 2 * output.size()) return std::nullopt;
  const auto nibble = [](char c) -> int {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
  };
  for (size_t i = 0; i < output.size(); ++i) {
    const int high = nibble(hex[2 * i]);
    const int low = nibble(hex[2 * i + 1]);
    if (high < 0 || low < 0) return std::nullopt;
    output[i] = static_cast<unsigned char>(high * 16 + low);
  }
  return output;
}

std::optional<LockedFile> lockFile(std::wstring_view path) {
  if (!isLocalDosPath(path)) return std::nullopt;
  std::wstring input(path);
  std::replace(input.begin(), input.end(), L'/', L'\\');
  Handle handle(CreateFileW(input.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                            FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
  BY_HANDLE_FILE_INFORMATION info{};
  if (!handle || GetFileType(handle.get()) != FILE_TYPE_DISK || !GetFileInformationByHandle(handle.get(), &info) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) return std::nullopt;
  auto canonical = finalDosPath(handle.get());
  if (canonical.empty()) return std::nullopt;
  return LockedFile{std::move(handle), std::move(canonical)};
}

std::wstring directoryOf(std::wstring_view path) {
  const auto index = path.find_last_of(L'\\');
  return std::wstring(path.substr(0, index == 2 ? 3 : index));
}

std::optional<Installation> currentUserInstallation(std::wstring_view executable) {
  const auto app = lockFile(executable);
  if (!app) return std::nullopt;
  std::optional<Installation> installed;
  for (const auto view : kRegistryViews) {
    // A machine-wide key, or inability to rule it out, makes the scope ambiguous.
    if (!absent(checkRegistration(HKEY_LOCAL_MACHINE, view))) return std::nullopt;
    const auto status = checkRegistration(HKEY_CURRENT_USER, view);
    if (absent(status)) continue;
    if (status != ERROR_SUCCESS) return std::nullopt;
    auto registration = readInstallation(view);
    if (!registration || registration->executable != app->path || !parseSemVer(registration->version)) return std::nullopt;
    // The HKCU uninstall key may be shared between registry views.
    if (installed && registration->version != installed->version) return std::nullopt;
    installed = std::move(registration);
  }
  return installed;
}

bool installerMatchesManifest(const LockedFile& file, const Sha256& expectedHash, std::int64_t expectedSize) {
  return bytesMatch(file.handle.get(), expectedHash, expectedSize);
}

bool isNewerIrisonicSetup(const LockedFile& file, std::wstring_view installedVersion) {
  const auto current = parseSemVer(installedVersion);
  DWORD unused = 0;
  constexpr DWORD flags = FILE_VER_GET_NEUTRAL;
  const DWORD size = GetFileVersionInfoSizeExW(flags, file.path.c_str(), &unused);
  if (!current || !size || size > 1024 * 1024) return false;
  std::vector<unsigned char> data(size);
  if (!GetFileVersionInfoExW(flags, file.path.c_str(), 0, size, data.data())) return false;
  void* values = nullptr;
  UINT bytes = 0;
  struct Translation { WORD language, codePage; };
  if (!VerQueryValueW(data.data(), L"\\VarFileInfo\\Translation", &values, &bytes) ||
      bytes < sizeof(Translation) || bytes % sizeof(Translation)) return false;
  const auto* translations = static_cast<const Translation*>(values);
  for (size_t i = 0; i < bytes / sizeof(Translation); ++i) {
    const auto [language, codePage] = translations[i];
    if (versionString(data, language, codePage, L"ProductName") != L"Irisonic" ||
        versionString(data, language, codePage, L"FileDescription") != L"Irisonic Desktop Setup") return false;
    const auto next = parseSemVer(versionString(data, language, codePage, L"ProductVersion"));
    if (!next || !newer(*next, *current)) return false;
  }
  return true;
}
} // namespace irisonic::winUpdate::native

#ifndef IRISONIC_WIN_UPDATE_NATIVE_ONLY
namespace irisonic::winUpdate {
bool canApplyInPlace(const QString& installedExe) {
  return native::currentUserInstallation(installedExe.toStdWString()).has_value();
}

bool verifyInstaller(const QString& absolutePath, const QByteArray& rawSha256, qint64 expectedSize) {
  native::Sha256 hash{};
  if (rawSha256.size() != static_cast<qsizetype>(hash.size())) return false;
  std::copy_n(rawSha256.constData(), hash.size(), hash.begin());
  const auto file = native::lockFile(absolutePath.toStdWString());
  return file && native::installerMatchesManifest(*file, hash, expectedSize);
}
} // namespace irisonic::winUpdate
#endif
#endif
