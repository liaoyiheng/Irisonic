#pragma once

#include <QString>

namespace irisonic {

class WinSingleInstance final {
public:
    explicit WinSingleInstance(const QString& mutexName =
                                   QStringLiteral("Local\\IrisonicQtSingleInstance"));
    ~WinSingleInstance();

    WinSingleInstance(const WinSingleInstance&) = delete;
    WinSingleInstance& operator=(const WinSingleInstance&) = delete;

    bool tryLock();
    static bool focusExistingWindow(const QString& windowTitle = QStringLiteral("Irisonic"));

private:
#ifdef Q_OS_WIN
    QString m_mutexName;
    void* m_mutex = nullptr;
#endif
};

} // namespace irisonic
