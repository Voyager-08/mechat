#include "chatserver.h"
#include "protocol.h"
#include <QSqlQuery>
#include <QSqlError>
#include <QDateTime>
#include <QFile>
#include <QDir>
#include <QDebug>
#include <QUuid>
#include <QtEndian>

namespace {
// 服务器所有数据路径都相对于进程工作目录（在 meChatServer 目录下启动即可），
// 不写死任何绝对路径，换机器部署时不需要改代码。
const QString kDatabasePath = QStringLiteral("../sql/sqlite/mechat.sqlite");
const QString kAvatarDir    = QStringLiteral("./images/avatar/");
}

ChatServer::ChatServer(QObject *parent)
    : QTcpServer(parent)
{
    m_database.connect(kDatabasePath);
}

void ChatServer::incomingConnection(qintptr socketDescriptor)
{
    QTcpSocket *socket = new QTcpSocket(this);
    socket->setSocketDescriptor(socketDescriptor);

    connect(socket, &QTcpSocket::disconnected, this, &ChatServer::onClientDisconnected);
    connect(socket, &QTcpSocket::readyRead, this, &ChatServer::onClientReadyRead);

    qInfo() << "新的连接建立:" << socketDescriptor;
}

void ChatServer::onClientDisconnected()
{
    QTcpSocket *socket = qobject_cast<QTcpSocket*>(sender());
    if (!socket) return;

    if (m_socketToUserId.contains(socket)) {
        QString userId = m_socketToUserId[socket];
        m_userIdToSocket.remove(userId);
        m_socketToUserId.remove(socket);
        m_socketBuffers.remove(socket);
        qInfo() << "用户离线:" << userId;
    }
    qInfo() << "客户端断开连接:" << socket->socketDescriptor();
    socket->deleteLater();
}

void ChatServer::onClientReadyRead()
{
    QTcpSocket *socket = qobject_cast<QTcpSocket*>(sender());
    if (!socket) return;

    m_socketBuffers[socket].append(socket->readAll());

    QByteArray body;
    uint16_t receivedCRC;

    while (unpackMessage(m_socketBuffers[socket], body, receivedCRC)) {
        // 先尝试 Protobuf 解析
        mechat::Packet packet;
        if (packet.ParseFromArray(body.constData(), body.size())
            && packet.type() > mechat::UNKNOWN
            && packet.type() <= mechat::OFFLINE_MESSAGE) {
            // Protobuf 解析成功且类型有效，按消息类型分发处理
            switch (packet.type()) {
                case mechat::LOGIN_REQUEST:
                    handleLoginRequest(packet, socket);
                    break;
                case mechat::REGISTER_REQUEST:
                    handleRegisterRequest(packet, socket);
                    break;
                case mechat::USER_INFO_REQUEST:
                    handleUserInfoRequest(packet, socket);
                    break;
                case mechat::FRIEND_LIST_REQUEST:
                    handleFriendListRequest(packet, socket);
                    break;
                case mechat::HEARTBEAT:
                    handleHeartbeat(packet, socket);
                    break;
                case mechat::SEARCH_FRIEND:
                    handleSearchFriend(packet, socket);
                    break;
                case mechat::ADD_FRIEND:
                    handleAddFriend(packet, socket);
                    break;
                case mechat::DELETE_FRIEND:
                    handleDeleteFriend(packet, socket);
                    break;
                case mechat::MESSAGE:
                    handleMessage(packet, socket);
                    break;
                case mechat::AVATAR_REQUEST:
                    handleAvatarRequest(packet, socket);
                    break;
                case mechat::AVATAR_DATA:
                    handleAvatarData(packet, socket);
                    break;
                case mechat::USER_STATUS:
                    handleUserStatus(packet, socket);
                    break;
                default:
                    qWarning() << "未知消息类型:" << packet.type();
                    break;
            }
        } else {
            qWarning() << "Protobuf 解析失败或消息类型无效";
        }
    }
}

void ChatServer::sendPacket(QTcpSocket *socket, const mechat::Packet &packet)
{
    std::string serialized;
    packet.SerializeToString(&serialized);
    QByteArray data = packMessage(QByteArray::fromStdString(serialized));
    socket->write(data);
    socket->flush();
}

void ChatServer::handleLoginRequest(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &req = packet.login_request();
    QString userId = QString::fromStdString(req.user_id());
    QString password = QString::fromStdString(req.password());

    qInfo() << "用户登录请求(用户ID):" << userId;

    QSqlQuery query(m_database.database());
    query.prepare("SELECT password FROM users WHERE user_Id = :userId");
    query.bindValue(":userId", userId);

    mechat::Packet response;
    response.set_type(mechat::LOGIN_RESULT);
    auto *result = response.mutable_login_result();

    if (!query.exec()) {
        qWarning() << "Sqlite 查询失败:" << query.lastError().text();
        result->set_result(false);
        result->set_reason("Database error");
        sendPacket(socket, response);
        return;
    }

    if (query.next()) {
        QString storedPassword = query.value(0).toString();
        if (storedPassword != password) {
            qInfo() << "登录失败: 密码错误，用户ID:" << userId;
            result->set_result(false);
            result->set_reason("账号或者密码错误");
            sendPacket(socket, response);
            return;
        }
    } else {
        qInfo() << "登录失败: 用户不存在，用户ID:" << userId;
        result->set_result(false);
        result->set_reason("用户不存在");
        sendPacket(socket, response);
        return;
    }

    m_socketToUserId[socket] = userId;
    m_userIdToSocket[userId] = socket;

    result->set_result(true);
    result->set_user_id(userId.toStdString());
    sendPacket(socket, response);
    qInfo() << "用户登录成功:" << userId;

    sendAvatarToClient(userId, socket);
}

void ChatServer::handleRegisterRequest(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &req = packet.register_request();
    QString userId = QString::fromStdString(req.user_id());
    QString userNick = QString::fromStdString(req.user_nick());
    QString password = QString::fromStdString(req.password());

    if (userId.isEmpty() || userNick.isEmpty() || password.isEmpty()) {
        qInfo() << "注册字段缺失";
        mechat::Packet response;
        response.set_type(mechat::REGISTER_RESULT);
        auto *result = response.mutable_register_result();
        result->set_result(false);
        result->set_reason("注册字段缺失");
        sendPacket(socket, response);
        return;
    }

    qInfo() << "收到注册请求,用户ID:" << userId << "，昵称:" << userNick;

    QSqlQuery query(m_database.database());
    query.prepare("SELECT user_Id FROM users WHERE user_Id = :userId");
    query.bindValue(":userId", userId);

    mechat::Packet response;
    response.set_type(mechat::REGISTER_RESULT);
    auto *result = response.mutable_register_result();

    if (query.exec() && query.next()) {
        qInfo() << "注册失败: 用户已存在，用户ID:" << userId;
        result->set_result(false);
        result->set_reason("用户ID已存在");
        sendPacket(socket, response);
        return;
    }

    query.prepare("INSERT INTO users (user_Id, user_Nick, password) VALUES (:userId, :userNick, :password)");
    query.bindValue(":userId", userId);
    query.bindValue(":userNick", userNick);
    query.bindValue(":password", password);

    if (query.exec()) {
        result->set_result(true);
        result->set_user_id(userId.toStdString());
        sendPacket(socket, response);
        qInfo() << "注册成功,用户ID:" << userId;
    } else {
        result->set_result(false);
        result->set_reason("操作无效");
        sendPacket(socket, response);
        qInfo() << "注册失败,用户ID:" << userId << query.lastError().text();
    }
}

void ChatServer::handleUserInfoRequest(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &req = packet.user_info_request();
    QString userId = QString::fromStdString(req.user_id());

    if (userId.isEmpty()) {
        qInfo() << "用户信息字段缺失";
        return;
    }

    qInfo() << "收到用户信息请求,用户ID:" << userId;

    QSqlQuery query(m_database.database());
    query.prepare("SELECT user_id, user_nick, email, created_at, motto, avatar_path, sex FROM users WHERE user_id = :userId");
    query.bindValue(":userId", userId);

    mechat::Packet response;
    response.set_type(mechat::USER_INFO);
    auto *info = response.mutable_user_info();

    if (query.exec() && query.next()) {
        info->set_user_id(query.value(0).toString().toStdString());
        info->set_user_nick(query.value(1).toString().toStdString());
        info->set_user_email(query.value(2).toString().toStdString());
        info->set_user_registration_date(query.value(3).toString().toStdString());
        info->set_user_motto(query.value(4).toString().toStdString());
        info->set_user_sex(query.value(6).toInt());
        info->set_user_status("online");
    } else {
        qInfo() << "用户信息查询失败,用户ID:" << userId << query.lastError().text();
    }

    sendPacket(socket, response);
}

void ChatServer::handleUserStatus(const mechat::Packet &packet, QTcpSocket *socket)
{
    if (!m_socketToUserId.contains(socket)) {
        qInfo() << "未登录用户尝试发送 user_status";
        socket->close();
        return;
    }

    const auto &req = packet.user_status();
    QString userId = m_socketToUserId[socket];
    bool online = req.online();

    qInfo() << "用户状态更新:" << userId << "->" << (online ? "online" : "offline");

    mechat::Packet broadcast;
    broadcast.set_type(mechat::USER_STATUS);
    auto *status = broadcast.mutable_user_status();
    status->set_user_id(userId.toStdString());
    status->set_online(online);

    for (auto it = m_userIdToSocket.constBegin(); it != m_userIdToSocket.constEnd(); ++it) {
        if (it.value() != socket) {
            sendPacket(it.value(), broadcast);
        }
    }
}

void ChatServer::handleMessage(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &msg = packet.chat_message();
    QString sender = QString::fromStdString(msg.sender());
    QString receiver = QString::fromStdString(msg.receiver());
    QString content = QString::fromStdString(msg.content());
    QString datetime = QString::fromStdString(msg.timestamp());

    if (sender.isEmpty() || receiver.isEmpty() || content.isEmpty()) {
        qInfo() << "消息字段缺失";
        return;
    }

    qInfo() << "收到消息，发送者:" << sender << "→ 接收者:" << receiver << "时间:" << datetime;

    QSqlQuery query(m_database.database());
    query.prepare("INSERT INTO messages (sender_id, receiver_id, comment, message_type, datetime) VALUES (:senderId, :receiverId, :content, :messageType, :datetime)");
    query.bindValue(":senderId", sender);
    query.bindValue(":receiverId", receiver);
    query.bindValue(":content", content);
    query.bindValue(":messageType", "text");
    query.bindValue(":datetime", datetime);

    if (!query.exec()) {
        qWarning() << "保存消息到数据库失败:" << query.lastError().text();
    } else {
        qInfo() << "消息已保存到数据库，发送者:" << sender << "→ 接收者:" << receiver;
    }

    QTcpSocket *target = m_userIdToSocket.value(receiver, nullptr);
    if (target) {
        sendPacket(target, packet);
    } else {
        qInfo() << "目标用户不在线:" << receiver;
        QString messageUuid = QUuid::createUuid().toString();
        QSqlQuery offlineQuery(m_database.database());
        offlineQuery.prepare("INSERT INTO offline_messages (message_uuid, sender_id, receiver_id, content, message_type, datetime) VALUES (:uuid, :senderId, :receiverId, :content, :messageType, :datetime)");
        offlineQuery.bindValue(":uuid", messageUuid);
        offlineQuery.bindValue(":senderId", sender);
        offlineQuery.bindValue(":receiverId", receiver);
        offlineQuery.bindValue(":content", content);
        offlineQuery.bindValue(":messageType", "text");
        offlineQuery.bindValue(":datetime", datetime);

        if (!offlineQuery.exec()) {
            qWarning() << "保存离线消息失败:" << offlineQuery.lastError().text();
        } else {
            qInfo() << "离线消息已存储，发送者:" << sender << "→ 接收者:" << receiver;
        }
    }
}

void ChatServer::handleHeartbeat(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &req = packet.heartbeat();
    QString userId = QString::fromStdString(req.user_id());

    if (userId.isEmpty()) {
        qInfo() << "心跳消息字段缺失";
        return;
    }

    qInfo() << "收到心跳消息，用户ID:" << userId;

    mechat::Packet response;
    response.set_type(mechat::HEARTBEAT_RESPONSE);
    auto *resp = response.mutable_heartbeat_response();
    resp->set_user_id(userId.toStdString());

    sendPacket(socket, response);
    qInfo() << "响应心跳消息给用户:" << userId;
}

void ChatServer::handleFriendListRequest(const mechat::Packet &packet, QTcpSocket *socket)
{
    QString userId = m_socketToUserId[socket];

    if (userId.isEmpty()) {
        qInfo() << "加载好友字段缺失";
        return;
    }

    qInfo() << "收到加载好友请求,用户ID:" << userId;

    QSqlQuery query(m_database.database());
    query.prepare("SELECT friend_Id, friend_note FROM friendships WHERE user_Id = :userId");
    query.bindValue(":userId", userId);

    mechat::Packet response;
    response.set_type(mechat::FRIEND_LIST);
    auto *friendList = response.mutable_friend_list();

    if (query.exec()) {
        while (query.next()) {
            QString friendId = query.value(0).toString();
            QString friendNote = query.value(1).toString();

            QSqlQuery userQuery(m_database.database());
            userQuery.prepare("SELECT user_nick, avatar_path, motto, email FROM users WHERE user_id = :friendId");
            userQuery.bindValue(":friendId", friendId);

            auto *friendInfo = friendList->add_friends();
            friendInfo->set_friend_id(friendId.toStdString());
            friendInfo->set_friend_note(friendNote.toStdString());

            if (userQuery.exec() && userQuery.next()) {
                friendInfo->set_friend_nick(userQuery.value(0).toString().toStdString());
                friendInfo->set_motto(userQuery.value(2).toString().toStdString());
                friendInfo->set_email(userQuery.value(3).toString().toStdString());
            } else {
                friendInfo->set_friend_nick("未知用户");
                friendInfo->set_motto("该用户不存在或信息有误");
            }

            sendAvatarToClient(friendId, socket);
        }

        qInfo() << "加载好友成功,用户ID:" << userId << "，好友数量:" << friendList->friends_size();
    } else {
        qInfo() << "查询好友列表失败,用户ID:" << userId << query.lastError().text();
    }

    sendPacket(socket, response);
    sendOfflineMessages(socket, userId);
}

void ChatServer::sendOfflineMessages(QTcpSocket *socket, const QString &userId)
{
    QSqlQuery offlineQuery(m_database.database());
    offlineQuery.prepare("SELECT id, message_uuid, sender_id, content, message_type, datetime FROM offline_messages WHERE receiver_id = :userId ORDER BY datetime ASC");
    offlineQuery.bindValue(":userId", userId);

    if (offlineQuery.exec()) {
        int offlineMsgCount = 0;
        while (offlineQuery.next()) {
            int msgId = offlineQuery.value(0).toInt();
            QString senderId = offlineQuery.value(2).toString();
            QString content = offlineQuery.value(3).toString();
            QString datetime = offlineQuery.value(5).toString();

            mechat::Packet packet;
            packet.set_type(mechat::OFFLINE_MESSAGE);
            auto *offlineMsg = packet.mutable_offline_message();
            auto *msg = offlineMsg->add_messages();
            msg->set_sender(senderId.toStdString());
            msg->set_receiver(userId.toStdString());
            msg->set_content(content.toStdString());
            msg->set_timestamp(datetime.toStdString());

            sendPacket(socket, packet);
            offlineMsgCount++;

            QSqlQuery deleteQuery(m_database.database());
            deleteQuery.prepare("DELETE FROM offline_messages WHERE id = :id");
            deleteQuery.bindValue(":id", msgId);
            if (!deleteQuery.exec()) {
                qWarning() << "删除离线消息失败:" << deleteQuery.lastError().text();
            }
        }
        if (offlineMsgCount > 0) {
            qInfo() << "已发送" << offlineMsgCount << "条离线消息给用户:" << userId;
        }
    } else {
        qWarning() << "查询离线消息失败:" << offlineQuery.lastError().text();
    }
}

void ChatServer::handleAddFriend(const mechat::Packet &packet, QTcpSocket *socket)
{
    QString userId = m_socketToUserId[socket];
    const auto &req = packet.add_friend();
    QString friendId = QString::fromStdString(req.friend_id());

    QString friendNick;
    QSqlQuery query(m_database.database());
    query.prepare("SELECT user_nick FROM users WHERE user_id = :friendId");
    query.bindValue(":friendId", friendId);

    mechat::Packet response;
    response.set_type(mechat::ADD_FRIEND_RESULT);
    auto *result = response.mutable_add_friend_result();

    if (query.exec() && query.next()) {
        friendNick = query.value(0).toString();
    } else {
        qInfo() << "添加好友失败,用户ID:" << userId << "原因:" << query.lastError().text();
        result->set_result(false);
        result->set_reason("添加失败");
        sendPacket(socket, response);
        return;
    }

    query.prepare("INSERT INTO friendships (user_Id, friend_Id, friend_note) VALUES (:userId, :friendId, :friendNick)");
    query.bindValue(":userId", userId);
    query.bindValue(":friendId", friendId);
    query.bindValue(":friendNick", friendNick);

    if (query.exec()) {
        result->set_result(true);
        result->set_friend_id(friendId.toStdString());
        result->set_friend_nick(friendNick.toStdString());
        sendPacket(socket, response);
        qInfo() << "添加好友成功,用户ID:" << userId << "，好友ID:" << friendId << "，昵称:" << friendNick;
        sendAvatarToClient(friendId, socket);
    } else {
        result->set_result(false);
        result->set_reason(query.lastError().text().toStdString());
        sendPacket(socket, response);
        qInfo() << "添加好友失败,用户ID:" << userId << "原因:" << query.lastError().text();
    }
}

void ChatServer::handleSearchFriend(const mechat::Packet &packet, QTcpSocket *socket)
{
    QString userId = m_socketToUserId[socket];
    const auto &req = packet.search_friend();
    QString friendStr = QString::fromStdString(req.text());

    if (friendStr.isEmpty()) {
        qWarning() << "搜索好友字段为空";
        return;
    }

    qInfo() << "收到搜索好友请求,用户搜索字段:" << friendStr;

    QSqlQuery query(m_database.database());
    QString queryString = QString(
        "SELECT DISTINCT user_id, user_nick FROM users "
        "WHERE (user_nick LIKE ? OR user_id LIKE ?) "
        "AND user_id != ? "
        "AND user_id NOT IN ( "
        "    SELECT friend_id FROM friendships "
        "    WHERE user_id = ? "
        ")"
    );

    query.prepare(queryString);
    query.addBindValue("%" + friendStr + "%");
    query.addBindValue("%" + friendStr + "%");
    query.addBindValue(userId);
    query.addBindValue(userId);

    mechat::Packet response;
    response.set_type(mechat::SEARCH_FRIEND_LIST);
    auto *result = response.mutable_search_friend_list();

    if (!query.exec()) {
        qWarning() << "搜索好友查询失败:" << query.lastError().text();
        result->set_result(false);
    } else {
        result->set_result(true);
        while (query.next()) {
            QString userId = query.value(0).toString();
            QString userNick = query.value(1).toString();
            qInfo() << "搜索到用户:" << userId << "，昵称:" << userNick;

            auto *friendInfo = result->add_friends();
            friendInfo->set_friend_id(userId.toStdString());
            friendInfo->set_friend_nick(userNick.toStdString());

            sendAvatarToClient(userId, socket);
        }
        qInfo() << "搜索完成，找到" << result->friends_size() << "个匹配的用户";
    }

    sendPacket(socket, response);
}

void ChatServer::handleDeleteFriend(const mechat::Packet &packet, QTcpSocket *socket)
{
    QString userId = m_socketToUserId[socket];
    const auto &req = packet.delete_friend();
    QString friendId = QString::fromStdString(req.friend_id());

    QSqlQuery query(m_database.database());
    query.prepare("DELETE FROM friendships WHERE user_Id = :userId AND friend_Id = :friendId");
    query.bindValue(":userId", userId);
    query.bindValue(":friendId", friendId);

    mechat::Packet response;
    response.set_type(mechat::DELETE_FRIEND_RESULT);
    auto *result = response.mutable_delete_friend_result();

    if (query.exec()) {
        result->set_result(true);
        result->set_friend_id(friendId.toStdString());
        qInfo() << "删除好友成功,用户ID:" << userId << ",好友ID:" << friendId;
    } else {
        result->set_result(false);
        result->set_friend_id(friendId.toStdString());
        qInfo() << "删除好友失败,用户ID:" << userId << "原因:" << query.lastError().text();
    }

    sendPacket(socket, response);
}

void ChatServer::handleAvatarRequest(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &req = packet.avatar_request();
    QString userId = QString::fromStdString(req.user_id());
    sendAvatarToClient(userId, socket);
}

void ChatServer::sendAvatarToClient(const QString &userId, QTcpSocket *socket)
{
    QString avatarPath = kAvatarDir + userId + ".png";
    QFile file(avatarPath);

    if (!file.exists()) {
        qInfo() << "头像文件不存在:" << avatarPath;
        return;
    }

    if (!file.open(QIODevice::ReadOnly)) {
        qWarning() << "打开头像文件失败:" << avatarPath;
        return;
    }

    QByteArray fileData = file.readAll();
    file.close();

    // 使用 Protobuf 的 AVATAR_DATA 类型，和客户端一致
    mechat::Packet packet;
    packet.set_type(mechat::AVATAR_DATA);
    auto *avatar = packet.mutable_avatar_data();
    avatar->set_user_id(userId.toStdString());
    avatar->set_avatar_data(fileData.constData(), fileData.size());

    sendPacket(socket, packet);

    qInfo() << "已发送头像数据给用户:" << userId << ", 大小:" << fileData.size() << "字节";
}

void ChatServer::handleAvatarData(const mechat::Packet &packet, QTcpSocket *socket)
{
    const auto &avatar = packet.avatar_data();
    QString userId = QString::fromStdString(avatar.user_id());
    QByteArray fileData(avatar.avatar_data().data(), static_cast<int>(avatar.avatar_data().size()));

    if (fileData.isEmpty()) {
        qWarning() << "头像图片数据为空";
        return;
    }

    // 保存头像到文件（目录不存在时自动创建）
    QDir().mkpath(kAvatarDir);
    QString avatarPath = kAvatarDir + userId + ".png";
    QFile file(avatarPath);

    if (!file.open(QIODevice::WriteOnly)) {
        qWarning() << "打开头像文件失败:" << avatarPath;
        return;
    }

    file.write(fileData);
    file.close();

    qInfo() << "已保存头像数据到文件:" << avatarPath << ", 大小:" << fileData.size() << "字节";
}
