#include "WinSingleInstance.h"

#ifdef Q_OS_WIN
#include <windows.h>

#include <iterator>
#include <string>
#include <string_view>
#endif

namespace irisonic {

#ifdef Q_OS_WIN
namespace {

struct WindowSearch {
    std::wstring_view title;
    std::wstring titleBuffer;
    DWORD currentProcessId;
    HWND match = nullptr;
};

bool isQtWindowClass(std::wstring_view windowClass)
{
    if (!windowClass.starts_with(L"Qt")) {
        return false;
    }
    // Qt prefixes the window class with its version digits (e.g. Qt683QWindowIcon).
    const auto suffix = windowClass.find_first_not_of(L"0123456789", 2);
    return suffix != 2 && suffix != std::wstring_view::npos &&
           windowClass.substr(suffix).starts_with(L"QWindow");
}

BOOL CALLBACK findMatchingWindow(HWND hwnd, LPARAM context)
{
    auto& search = *reinterpret_cast<WindowSearch*>(context);
    DWORD processId = 0;
    GetWindowThreadProcessId(hwnd, &processId);
    if (processId == search.currentProcessId || !IsWindowVisible(hwnd) ||
        GetWindow(hwnd, GW_OWNER)) {
        return TRUE;
    }

    wchar_t windowClass[256];
    const int classLength = GetClassNameW(hwnd, windowClass,
                                          static_cast<int>(std::size(windowClass)));
    if (!isQtWindowClass(std::wstring_view(windowClass, static_cast<std::size_t>(classLength)))) {
        return TRUE;
    }

    const int titleLength = GetWindowTextW(hwnd, search.titleBuffer.data(),
                                          static_cast<int>(search.titleBuffer.size()));
    if (titleLength == 0 ||
        std::wstring_view(search.titleBuffer.data(), static_cast<std::size_t>(titleLength)) !=
            search.title) {
        return TRUE;
    }

    search.match = hwnd;
    return FALSE;
}

} // namespace
#endif

WinSingleInstance::WinSingleInstance(const QString& mutexName)
#ifdef Q_OS_WIN
    : m_mutexName(mutexName)
#endif
{
#ifndef Q_OS_WIN
    Q_UNUSED(mutexName);
#endif
}

WinSingleInstance::~WinSingleInstance()
{
#ifdef Q_OS_WIN
    if (m_mutex) {
        CloseHandle(m_mutex);
    }
#endif
}

bool WinSingleInstance::tryLock()
{
#ifdef Q_OS_WIN
    if (m_mutex) {
        return true;
    }

    const std::wstring name = m_mutexName.toStdWString();
    // Keeping the named object alive is enough to distinguish a second launch.
    SetLastError(ERROR_SUCCESS);
    const HANDLE mutex = CreateMutexW(nullptr, FALSE, name.c_str());
    const DWORD error = GetLastError();
    if (!mutex) {
        return false;
    }
    if (error == ERROR_ALREADY_EXISTS) {
        CloseHandle(mutex);
        return false;
    }
    m_mutex = mutex;
#endif
    return true;
}

bool WinSingleInstance::focusExistingWindow(const QString& windowTitle)
{
#ifdef Q_OS_WIN
    if (windowTitle.isEmpty()) {
        return false;
    }

    const std::wstring title = windowTitle.toStdWString();
    // The extra character distinguishes a longer title with the same prefix.
    WindowSearch search{title, std::wstring(title.size() + 2, L'\0'), GetCurrentProcessId()};
    EnumWindows(findMatchingWindow, reinterpret_cast<LPARAM>(&search));
    if (!search.match) {
        return false;
    }
    if (IsIconic(search.match)) {
        ShowWindow(search.match, SW_RESTORE);
    }
    SetForegroundWindow(search.match);
    return true;
#else
    Q_UNUSED(windowTitle);
    return false;
#endif
}

} // namespace irisonic
