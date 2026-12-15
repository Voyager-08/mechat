#include <QApplication>
#include <QThread>
#include <QLoggingCategory>
#include "src/core/main/mainwindow.h"
#include "src/event/eventbus.h"
#include "src/network/networkmanager.h"
#include "src/sql/databasemanager.h"

int main(int argc, char *argv[])
{
#ifdef QT_NO_DEBUG
    QLoggingCategory::setFilterRules("*.debug=false");
#endif

    QApplication app(argc, argv);
    
    // 创建事件总线（Composition Root）
    EventBus eventBus;

    // 数据加载器（在子线程中运行）
    QThread dataLoaderThread;
    auto *databaseManager = new DatabaseManager;
    databaseManager->moveToThread(&dataLoaderThread);
    QObject::connect(&dataLoaderThread, &QThread::started, databaseManager, &DatabaseManager::initDatabase);
    QObject::connect(&dataLoaderThread, &QThread::finished, databaseManager, &QObject::deleteLater);
    dataLoaderThread.start();
    
    // 网络管理器（在子线程中运行）
    QThread networkThread;
    auto *networkManager = new NetworkManager;
    networkManager->moveToThread(&networkThread);
    QObject::connect(&networkThread, &QThread::started, networkManager, &NetworkManager::initNetwork);
    QObject::connect(&networkThread, &QThread::finished, networkManager, &QObject::deleteLater);
    networkThread.start();

    // 主窗口（Composition Root，负责组装所有依赖）
    MainWindow window(&eventBus, networkManager, databaseManager);

    window.show();
    int ret = app.exec();
    
    // 让套接字和 SQLite 连接在各自的工作线程中释放。
    networkThread.quit();
    dataLoaderThread.quit();
    networkThread.wait();
    dataLoaderThread.wait();

    return ret;
}
