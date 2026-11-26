#ifndef CHATSERVER_H
#define CHATSERVER_H

#include <QTcpServer>
#include <QTcpSocket>
#include <QMap>
#include <QByteArray>

#include "database.h"
#include "message.pb.h"

class ChatServer : public QTcpServer
{
    Q_OBJECT

public:
    explicit ChatServer(QObject *parent = nullptr);

protected:
    void incomingConnection(qintptr socketDescriptor) override;

private slots:
    void onClientDisconnected();
    void onClientReadyRead();

private:
    QMap<QTcpSocket*, QString> m_socketToUserId;
    QMap<QString, QTcpSocket*> m_userIdToSocket;
    QMap<QTcpSocket*, QByteArray> m_socketBuffers;
    Database m_database;

    // 处理各种消息类型
    void handleLoginRequest(const mechat::Packet &packet, QTcpSocket *socket);
    void handleRegisterRequest(const mechat::Packet &packet, QTcpSocket *socket);
    void handleUserInfoRequest(const mechat::Packet &packet, QTcpSocket *socket);
    void handleFriendListRequest(const mechat::Packet &packet, QTcpSocket *socket);
    void handleHeartbeat(const mechat::Packet &packet, QTcpSocket *socket);
    void handleSearchFriend(const mechat::Packet &packet, QTcpSocket *socket);
    void handleAddFriend(const mechat::Packet &packet, QTcpSocket *socket);
    void handleDeleteFriend(const mechat::Packet &packet, QTcpSocket *socket);
    void handleMessage(const mechat::Packet &packet, QTcpSocket *socket);
    void handleAvatarRequest(const mechat::Packet &packet, QTcpSocket *socket);
    void handleAvatarData(const mechat::Packet &packet, QTcpSocket *socket);
    void handleUserStatus(const mechat::Packet &packet, QTcpSocket *socket);

    // 发送 Packet 给客户端（使用 Protobuf）
    void sendPacket(QTcpSocket *socket, const mechat::Packet &packet);

    // 辅助函数
    void sendOfflineMessages(QTcpSocket *socket, const QString &userId);
    void sendAvatarToClient(const QString &userId, QTcpSocket *socket);
};

#endif // CHATSERVER_H
