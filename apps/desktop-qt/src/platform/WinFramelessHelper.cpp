#include "WinFramelessHelper.h"

#ifdef Q_OS_WIN
#include <QCoreApplication>
#include <QWindow>
#include <QtCore/qt_windows.h>

#include <dwmapi.h>
#include <shellapi.h>
#include <windowsx.h>

#include <algorithm>
#endif

namespace irisonic {

#ifdef Q_OS_WIN
namespace {

constexpr DWORD immersiveDarkModeAttribute = 20;
constexpr DWORD legacyImmersiveDarkModeAttribute = 19;
constexpr DWORD cornerPreferenceAttribute = 33;
constexpr DWORD borderColorAttribute = 34;
constexpr DWORD doNotRoundCorners = 1;
constexpr DWORD roundCorners = 2;
constexpr DWORD colorNone = 0xFFFFFFFE;
constexpr int roundedCornerRadiusDip = 12;
constexpr LONG autoHideRevealPixels = 1;

bool shouldApplyWindowRegion()
{
    // RDP / Hyper-V indirect displays disable DWM DWMWCP_ROUND; apply a DPI-scaled region there.
    return GetSystemMetrics(SM_REMOTESESSION) != 0;
}

void syncWindowCorners(HWND hwnd, bool square)
{
    const DWORD preference = square ? doNotRoundCorners : roundCorners;
    DwmSetWindowAttribute(hwnd, cornerPreferenceAttribute, &preference,
                          static_cast<DWORD>(sizeof(preference)));
    if (square || IsIconic(hwnd) || !shouldApplyWindowRegion()) {
        SetWindowRgn(hwnd, nullptr, TRUE);
        return;
    }
    RECT rect{};
    if (!GetWindowRect(hwnd, &rect)) {
        return;
    }
    const int width = rect.right - rect.left;
    const int height = rect.bottom - rect.top;
    if (width <= 0 || height <= 0) {
        return;
    }
    const int dpi = static_cast<int>(GetDpiForWindow(hwnd));
    const int diameter = std::max(12, MulDiv(roundedCornerRadiusDip * 2, dpi, USER_DEFAULT_SCREEN_DPI));
    HRGN region = CreateRoundRectRgn(0, 0, width + 1, height + 1, diameter, diameter);
    if (region) {
        if (SetWindowRgn(hwnd, region, TRUE) == 0) {
            DeleteObject(region);
        }
    }
}

void applyDarkMode(HWND hwnd, bool dark)
{
    const BOOL enabled = dark ? TRUE : FALSE;
    if (FAILED(DwmSetWindowAttribute(hwnd, immersiveDarkModeAttribute, &enabled,
                                     static_cast<DWORD>(sizeof(enabled))))) {
        DwmSetWindowAttribute(hwnd, legacyImmersiveDarkModeAttribute, &enabled,
                              static_cast<DWORD>(sizeof(enabled)));
    }
}

void insetAutoHideEdges(RECT& workArea, const RECT& monitorArea)
{
    APPBARDATA bar{};
    bar.cbSize = static_cast<DWORD>(sizeof(bar));
    bar.rc = monitorArea;
    const auto hasAutoHideBar = [&bar](UINT edge) {
        bar.uEdge = edge;
        return SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &bar) != 0;
    };

    // An auto-hidden bar needs a reveal strip only where no space is reserved.
    if (workArea.left == monitorArea.left && hasAutoHideBar(ABE_LEFT)) {
        workArea.left += autoHideRevealPixels;
    }
    if (workArea.top == monitorArea.top && hasAutoHideBar(ABE_TOP)) {
        workArea.top += autoHideRevealPixels;
    }
    if (workArea.right == monitorArea.right && hasAutoHideBar(ABE_RIGHT)) {
        workArea.right -= autoHideRevealPixels;
    }
    if (workArea.bottom == monitorArea.bottom && hasAutoHideBar(ABE_BOTTOM)) {
        workArea.bottom -= autoHideRevealPixels;
    }
}

void fitMaximizedClientArea(HWND hwnd, RECT& clientArea)
{
    MONITORINFO info{};
    info.cbSize = static_cast<DWORD>(sizeof(info));
    const HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    if (!GetMonitorInfoW(monitor, &info)) {
        return;
    }

    clientArea = info.rcWork;
    insetAutoHideEdges(clientArea, info.rcMonitor);
}

LRESULT resizeHitTest(HWND hwnd, LPARAM position, int dipWidth)
{
    RECT windowRect{};
    if (dipWidth == 0 || !GetWindowRect(hwnd, &windowRect)) {
        return HTCLIENT;
    }

    const LONG x = GET_X_LPARAM(position);
    const LONG y = GET_Y_LPARAM(position);
    if (x < windowRect.left || x >= windowRect.right ||
        y < windowRect.top || y >= windowRect.bottom) {
        return HTCLIENT;
    }

    const int dpi = static_cast<int>(GetDpiForWindow(hwnd));
    const int border = MulDiv(dipWidth, dpi, USER_DEFAULT_SCREEN_DPI);
    const bool left = x - windowRect.left < border;
    const bool right = windowRect.right - x <= border;
    if (y - windowRect.top < border) {
        return left ? HTTOPLEFT : right ? HTTOPRIGHT : HTTOP;
    }
    if (windowRect.bottom - y <= border) {
        return left ? HTBOTTOMLEFT : right ? HTBOTTOMRIGHT : HTBOTTOM;
    }
    return left ? HTLEFT : right ? HTRIGHT : HTCLIENT;
}

} // namespace
#endif

WinFramelessHelper::WinFramelessHelper(QObject* parent)
    : QObject(parent)
{
}

WinFramelessHelper::~WinFramelessHelper()
{
#ifdef Q_OS_WIN
    if (auto* app = QCoreApplication::instance()) {
        app->removeNativeEventFilter(this);
    }
#endif
}

void WinFramelessHelper::attach(QWindow* window)
{
#ifdef Q_OS_WIN
    auto* app = QCoreApplication::instance();
    if (!window || !app || (m_hwnd && m_window == window)) {
        return;
    }
    // Let Qt use its native maximize/restore path. The event filter removes
    // the visible frame while keeping Qt's flags and HWND styles in agreement.
    window->setFlags((window->flags() & ~Qt::FramelessWindowHint)
                     | Qt::WindowTitleHint | Qt::WindowSystemMenuHint
                     | Qt::WindowMinMaxButtonsHint | Qt::WindowCloseButtonHint);
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    if (!hwnd || hwnd == m_hwnd) {
        return;
    }

    QObject::disconnect(m_windowDestroyed);
    QObject::disconnect(m_windowStateChanged);
    m_hwnd = hwnd;
    m_window = window;
    m_windowDestroyed = connect(window, &QObject::destroyed, this, [this] {
        m_hwnd = nullptr;
        m_window = nullptr;
    });
    m_windowStateChanged = connect(window, &QWindow::windowStateChanged,
                                   this, &WinFramelessHelper::queueCornerSync);
    app->installNativeEventFilter(this);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOMOVE |
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);

    const MARGINS margins{0, 0, 0, 1};
    DwmExtendFrameIntoClientArea(hwnd, &margins);
    if (shouldApplyWindowRegion()) {
        DwmSetWindowAttribute(hwnd, borderColorAttribute, &colorNone,
                              static_cast<DWORD>(sizeof(colorNone)));
    }
    applyDarkMode(hwnd, m_darkMode);
    queueCornerSync();
#else
    Q_UNUSED(window);
#endif
}

#ifdef Q_OS_WIN
void WinFramelessHelper::queueCornerSync()
{
    if (m_cornerSyncPending) {
        return;
    }
    m_cornerSyncPending = true;
    // Qt changes HWND styles and placement before publishing its window state.
    QMetaObject::invokeMethod(this, [this] {
        if (m_hwnd) {
            const auto state = m_window->windowStates();
            syncWindowCorners(m_hwnd, state.testAnyFlags(Qt::WindowFullScreen | Qt::WindowMaximized));
        }
        m_cornerSyncPending = false;
    }, Qt::QueuedConnection);
}
#endif

void WinFramelessHelper::setDarkMode(bool dark)
{
#ifdef Q_OS_WIN
    m_darkMode = dark;
    if (m_hwnd) {
        applyDarkMode(m_hwnd, dark);
    }
#else
    Q_UNUSED(dark);
#endif
}

void WinFramelessHelper::setResizeBorderWidth(int dipWidth)
{
#ifdef Q_OS_WIN
    m_resizeBorderWidth = std::max(0, dipWidth);
#else
    Q_UNUSED(dipWidth);
#endif
}

bool WinFramelessHelper::nativeEventFilter(const QByteArray& eventType, void* message,
                                           qintptr* result)
{
#ifdef Q_OS_WIN
    if (!m_hwnd || (eventType != "windows_generic_MSG" &&
                    eventType != "windows_dispatcher_MSG")) {
        return false;
    }
    const auto* msg = static_cast<const MSG*>(message);
    if (msg->hwnd != m_hwnd) {
        return false;
    }

    if (msg->message == WM_NCCALCSIZE && msg->wParam == TRUE) {
        const auto style = static_cast<DWORD>(GetWindowLongPtrW(m_hwnd, GWL_STYLE));
        // Qt removes WS_THICKFRAME before sending the fullscreen frame change.
        if ((style & WS_THICKFRAME) && IsZoomed(m_hwnd)) {
            auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(msg->lParam);
            fitMaximizedClientArea(m_hwnd, params->rgrc[0]);
        }
        *result = 0;
        return true;
    }
    if (msg->message == WM_NCHITTEST) {
        const auto state = m_window->windowStates();
        if (state.testAnyFlags(Qt::WindowFullScreen | Qt::WindowMaximized)) {
            *result = HTCLIENT;
            return true;
        }
        const LRESULT hit = resizeHitTest(m_hwnd, msg->lParam, m_resizeBorderWidth);
        if (hit != HTCLIENT) {
            *result = hit;
            return true;
        }
    }
    if (msg->message == WM_SIZE || msg->message == WM_DPICHANGED) {
        queueCornerSync();
    }
    if (msg->message == WM_NCDESTROY) {
        m_hwnd = nullptr;
    }
#else
    Q_UNUSED(eventType);
    Q_UNUSED(message);
    Q_UNUSED(result);
#endif
    return false;
}

} // namespace irisonic
