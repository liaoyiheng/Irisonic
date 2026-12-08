#pragma once

#include <QAbstractNativeEventFilter>
#include <QObject>
#include <QtGui/qwindowdefs.h>

namespace irisonic {

class WinFramelessHelper final : public QObject, public QAbstractNativeEventFilter {
public:
    explicit WinFramelessHelper(QObject* parent = nullptr);
    ~WinFramelessHelper() override;

    void attach(QWindow* window);
    void setDarkMode(bool dark);
    void setResizeBorderWidth(int dipWidth);

    bool nativeEventFilter(const QByteArray& eventType, void* message,
                           qintptr* result) override;

private:
#ifdef Q_OS_WIN
    void queueCornerSync();

    HWND m_hwnd = nullptr;
    QWindow* m_window = nullptr;
    bool m_cornerSyncPending = false;
    QMetaObject::Connection m_windowDestroyed;
    QMetaObject::Connection m_windowStateChanged;
    int m_resizeBorderWidth = 6;
    bool m_darkMode = false;
#endif
};

} // namespace irisonic
