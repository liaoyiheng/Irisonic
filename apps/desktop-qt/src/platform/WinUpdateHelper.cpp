#include "WinUpdateTrust.h"

#ifdef _WIN32
#include <shellapi.h>

#include <limits>

namespace {
using namespace irisonic::winUpdate::native;
constexpr DWORD kAppExitTimeout = 60 * 1000;
constexpr DWORD kInstallTimeout = 30 * 60 * 1000;

struct Arguments {
  DWORD pid;
  std::wstring app;
  std::wstring installer;
  Sha256 hash;
  std::int64_t size;
};

template<typename Int>
std::optional<Int> positiveDecimal(std::wstring_view text) {
  Int value = 0;
  for (wchar_t ch : text) {
    if (ch < L'0' || ch > L'9') return std::nullopt;
    const auto digit = static_cast<Int>(ch - L'0');
    if (value > (std::numeric_limits<Int>::max() - digit) / 10) return std::nullopt;
    value = value * 10 + digit;
  }
  if (!value) return std::nullopt;
  return value;
}

std::optional<Arguments> arguments() {
  int count = 0;
  auto** argv = CommandLineToArgvW(GetCommandLineW(), &count);
  if (!argv) return std::nullopt;
  std::optional<Arguments> parsed;
  if (count == 7 && std::wstring_view(argv[1]) == L"--apply") {
    const auto pid = positiveDecimal<DWORD>(argv[2]);
    const auto size = positiveDecimal<std::int64_t>(argv[6]);
    const std::wstring_view text(argv[5]);
    std::string hex;
    if (text.size() == 64) {
      for (const wchar_t ch : text) hex.push_back(ch <= 0x7f ? static_cast<char>(ch) : '?');
    }
    const auto hash = parseSha256(hex);
    if (pid && size && hash) parsed = Arguments{*pid, argv[3], argv[4], *hash, *size};
  }
  LocalFree(argv);
  return parsed;
}

bool notElevated() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  const Handle tokenHandle(token);
  TOKEN_ELEVATION elevation{};
  DWORD size = sizeof(elevation);
  return GetTokenInformation(tokenHandle.get(), TokenElevation, &elevation, size, &size) && !elevation.TokenIsElevated;
}

bool parentIsExpected(HANDLE parent, const std::wstring& executable) {
  std::wstring path(32768, L'\0');
  DWORD length = static_cast<DWORD>(path.size());
  if (!QueryFullProcessImageNameW(parent, 0, path.data(), &length)) return false;
  const auto image = lockFile(std::wstring_view(path.data(), length));
  return image && image->path == executable;
}

std::optional<LockedFile> stagedInstaller(const std::wstring& path, const std::wstring& installedDirectory) {
  std::wstring module(32768, L'\0');
  const DWORD length = GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size()));
  if (length == 0 || length >= module.size()) return std::nullopt;
  const auto helper = lockFile(std::wstring_view(module.data(), length));
  auto installer = lockFile(path);
  if (!helper || !installer || helper->path.substr(helper->path.find_last_of(L'\\') + 1) != kHelperName ||
      helper->path == installer->path) return std::nullopt;
  const auto stage = directoryOf(helper->path);
  if (stage == installedDirectory || stage != directoryOf(installer->path)) return std::nullopt;
  return installer;
}

// Quote one argv element using Windows backslash/quote rules (including a trailing slash in /DIR=).
std::wstring quote(std::wstring_view value) {
  std::wstring result = L"\"";
  size_t slashes = 0;
  for (wchar_t ch : value) {
    if (ch == L'\\') { ++slashes; continue; }
    result.append(ch == L'"' ? slashes * 2 + 1 : slashes, L'\\');
    result.push_back(ch);
    slashes = 0;
  }
  result.append(slashes * 2, L'\\');
  result.push_back(L'"');
  return result;
}

Handle spawn(const std::wstring& executable, std::wstring command, const std::wstring& currentDirectory) {
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (!CreateProcessW(executable.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                      currentDirectory.c_str(), &startup, &process)) return Handle{};
  CloseHandle(process.hThread);
  return Handle(process.hProcess);
}

Handle launchInstaller(const Arguments& args, const Installation& installation) {
  const auto installer = stagedInstaller(args.installer, installation.directory);
  if (!installer || !std::wstring_view(installer->path).ends_with(L".exe")) return Handle{};
  const auto stage = directoryOf(installer->path);
  const Handle directory(CreateFileW(stage.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                    nullptr, OPEN_EXISTING,
                                    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
  BY_HANDLE_FILE_INFORMATION info{};
  if (!directory || !GetFileInformationByHandle(directory.get(), &info) ||
      !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
      !installerMatchesManifest(*installer, args.hash, args.size) ||
      !isNewerIrisonicSetup(*installer, installation.version)) return Handle{};
  // Retain the installer and staging-directory handles until CreateProcess has mapped the image.
  return spawn(installer->path, quote(installer->path) +
               L" /CURRENTUSER /SILENT /SUPPRESSMSGBOXES /NORESTART /NOCLOSEAPPLICATIONS /NORESTARTAPPLICATIONS"
               L" /RESTARTEXITCODE=20 " + quote(L"/DIR=" + installation.directory), stage);
}

int fail(int status, LPCWSTR message) {
  MessageBoxW(nullptr, message, L"Irisonic Update", MB_OK | MB_ICONERROR | MB_SETFOREGROUND);
  return status;
}

int apply(const Arguments& args) {
  if (!notElevated()) return fail(3, L"Automatic updates require a non-elevated current-user installation.");
  const Handle parent(OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, args.pid));
  const DWORD openError = parent ? ERROR_SUCCESS : GetLastError();
  const auto installation = currentUserInstallation(args.app);
  if (!installation) return fail(4, L"No unambiguous current-user Irisonic installation was found. Update manually.");
  if (parent && !parentIsExpected(parent.get(), installation->executable)) {
    return fail(5, L"The update was not started by the expected Irisonic process.");
  }
  // A nonexistent PID is allowed only as the detached-launch race; access denied or PID reuse is not.
  if (!parent && openError != ERROR_INVALID_PARAMETER) return fail(5, L"The Irisonic process could not be verified.");
  const Handle mutex(CreateMutexW(nullptr, TRUE, L"Local\\IrisonicQtUpdateHelper"));
  if (!mutex || GetLastError() == ERROR_ALREADY_EXISTS) {
    return fail(11, L"Another Irisonic update may be running. No additional setup was started.");
  }
  if (parent && WaitForSingleObject(parent.get(), kAppExitTimeout) != WAIT_OBJECT_0) {
    return fail(6, L"Irisonic did not exit in time. No update was started.");
  }
  const auto current = currentUserInstallation(installation->executable);
  if (!current || current->directory != installation->directory) {
    return fail(4, L"The Irisonic installation changed before the update. Update manually.");
  }
  const auto setup = launchInstaller(args, *current);
  if (!setup) return fail(7, L"Installer checks or launch failed. No update was applied. Install manually.");
  if (WaitForSingleObject(setup.get(), kInstallTimeout) != WAIT_OBJECT_0) {
    return fail(8, L"Setup did not finish in time. Wait for setup to finish before reopening Irisonic.");
  }
  DWORD exitCode = 0;
  if (!GetExitCodeProcess(setup.get(), &exitCode)) return fail(9, L"Unable to confirm whether setup finished successfully.");
  if (exitCode != 0) {
    if (exitCode == 20) return fail(9, L"Setup requires a reboot to finish. Irisonic was not restarted.");
    const auto message = L"Setup failed (exit code " + std::to_wstring(exitCode) + L"). Irisonic was not restarted.";
    return fail(9, message.c_str());
  }
  const auto app = lockFile(current->executable);
  if (!app || app->path != current->executable ||
      !spawn(app->path, quote(app->path), current->directory)) {
    return fail(10, L"Setup completed, but Irisonic could not be reopened. Open Irisonic manually.");
  }
  return 0;
}
} // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  if (!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)) {
    return fail(1, L"The updater could not initialize safely.");
  }
  const auto args = arguments();
  if (!args) return fail(2, L"Invalid update arguments. Start the update from Irisonic.");
  return apply(*args);
}
#endif
