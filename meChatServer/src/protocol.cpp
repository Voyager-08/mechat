#include "protocol.h"
#include <QDebug>

// 保持与你客户端完全一致的 CRC16 算法
uint16_t calculateCRC16(const QByteArray &data)
{
    uint16_t crc = 0xFFFF;
    for (int i = 0; i < data.size(); ++i) {
        crc ^= static_cast<uint8_t>(data[i]);
        for (int j = 0; j < 8; ++j) {
            if (crc & 0x0001) {
                crc = (crc >> 1) ^ 0xA001;
            } else {
                crc = crc >> 1;
            }
        }
    }
    return crc;
}

// ✅ 打包：与客户端 pack/packRawData 格式完全对齐
QByteArray packMessage(const QByteArray &protobufData)
{
    QByteArray packet;
    packet.reserve(HEADER_SIZE + protobufData.size());

    // MagicNum (2B, Big-Endian)
    packet.append(static_cast<char>((MAGIC_NUM >> 8) & 0xFF));
    packet.append(static_cast<char>(MAGIC_NUM & 0xFF));

    // PayloadLen (4B, Big-Endian)
    uint32_t len = static_cast<uint32_t>(protobufData.size());
    packet.append(static_cast<char>((len >> 24) & 0xFF));
    packet.append(static_cast<char>((len >> 16) & 0xFF));
    packet.append(static_cast<char>((len >> 8) & 0xFF));
    packet.append(static_cast<char>(len & 0xFF));

    // CRC16 (2B, Big-Endian)
    uint16_t crc = calculateCRC16(protobufData);
    packet.append(static_cast<char>((crc >> 8) & 0xFF));
    packet.append(static_cast<char>(crc & 0xFF));

    // Body
    packet.append(protobufData);
    return packet;
}

// 辅助函数实现
void PacketCodec::writeUint16(QByteArray &buf, uint16_t val)
{
    buf.append(static_cast<char>((val >> 8) & 0xFF));
    buf.append(static_cast<char>(val & 0xFF));
}

void PacketCodec::writeUint32(QByteArray &buf, uint32_t val)
{
    buf.append(static_cast<char>((val >> 24) & 0xFF));
    buf.append(static_cast<char>((val >> 16) & 0xFF));
    buf.append(static_cast<char>((val >> 8) & 0xFF));
    buf.append(static_cast<char>(val & 0xFF));
}

uint16_t PacketCodec::readUint16(const uchar *data)
{
    return (static_cast<uint16_t>(data[0]) << 8) | static_cast<uint16_t>(data[1]);
}

uint32_t PacketCodec::readUint32(const uchar *data)
{
    return (static_cast<uint32_t>(data[0]) << 24)
         | (static_cast<uint32_t>(data[1]) << 16)
         | (static_cast<uint32_t>(data[2]) << 8)
         | static_cast<uint32_t>(data[3]);
}

QByteArray PacketCodec::packRawData(const QByteArray &rawData)
{
    uint32_t payloadLen = static_cast<uint32_t>(rawData.size());
    uint16_t crc = calculateCRC16(rawData);

    QByteArray result;
    result.reserve(HEADER_SIZE + payloadLen);

    writeUint16(result, MAGIC_NUM);
    writeUint32(result, payloadLen);
    writeUint16(result, crc);
    result.append(rawData);

    return result;
}

bool PacketCodec::unpackRawData(QByteArray &buffer, QByteArray &rawData)
{
    while (buffer.size() >= HEADER_SIZE) {
        const uchar *d = reinterpret_cast<const uchar*>(buffer.constData());

        uint16_t magic = readUint16(d);
        if (magic != MAGIC_NUM) {
            buffer.remove(0, 1);
            continue;
        }

        uint32_t payloadLen = readUint32(d + 2);
        if (payloadLen > MAX_PAYLOAD_SIZE) {
            qWarning() << "Raw payload too large:" << payloadLen;
            buffer.remove(0, 1);
            continue;
        }

        int totalLen = HEADER_SIZE + static_cast<int>(payloadLen);
        if (buffer.size() < totalLen) {
            return false;
        }

        uint16_t receivedCRC = readUint16(d + 6);
        rawData = buffer.mid(HEADER_SIZE, payloadLen);

        uint16_t calculatedCRC = calculateCRC16(rawData);
        if (calculatedCRC != receivedCRC) {
            qWarning() << "Raw CRC mismatch";
            buffer.remove(0, totalLen);
            continue;
        }

        buffer.remove(0, totalLen);
        return true;
    }
    return false;
}

// ✅ 解包：与客户端 unpack/unpackRaw 逻辑对齐，并修复了服务端安全隐患
bool unpackMessage(QByteArray &buffer, QByteArray &body, uint16_t &receivedCRC)
{
    while (buffer.size() >= HEADER_SIZE) {
        const uchar *d = reinterpret_cast<const uchar*>(buffer.constData());

        // 1. 读魔数 (Big-Endian)
        uint16_t magic = (static_cast<uint16_t>(d[0]) << 8) | d[1];
        if (magic != MAGIC_NUM) {
            qWarning() << "Invalid magic number, skipping 1 byte";
            buffer.remove(0, 1); // ✅ 修复：跳过错误字节尝试重新同步，防止死锁
            continue;
        }

        // 2. 读长度 (Big-Endian)
        uint32_t payloadLen = (static_cast<uint32_t>(d[2]) << 24)

                            | (static_cast<uint32_t>(d[3]) << 16)
                            | (static_cast<uint32_t>(d[4]) << 8)
                            | d[5];

        // ✅ 新增：服务端必须有长度上限，防止恶意包导致 OOM
        if (payloadLen > MAX_PAYLOAD_SIZE) {
            qWarning() << "Payload too large:" << payloadLen;
            buffer.remove(0, 1);
            continue;
        }

        // 3. 检查数据是否完整
        int totalLen = HEADER_SIZE + static_cast<int>(payloadLen);
        if (buffer.size() < totalLen) {
            return false; // 数据不足，等待下次 readyRead
        }

        // 4. 读 CRC 并校验
        receivedCRC = (static_cast<uint16_t>(d[6]) << 8) | d[7];
        body = buffer.mid(HEADER_SIZE, payloadLen);

        uint16_t calculatedCRC = calculateCRC16(body);
        if (calculatedCRC != receivedCRC) {
            qWarning() << "CRC mismatch: recv=" << receivedCRC << " calc=" << calculatedCRC;
            buffer.remove(0, totalLen); // 丢弃这个坏包
            continue;
        }

        // 5. 解包成功，移除已处理数据
        buffer.remove(0, totalLen);
        return true;
    }
    return false;
}

// 带类型标识的打包函数
QByteArray packTypedMessage(uint8_t msgType, const QByteArray &data)
{
    // 在数据前添加类型标识
    QByteArray payload;
    payload.reserve(1 + data.size());
    payload.append(static_cast<char>(msgType));
    payload.append(data);

    return packMessage(payload);
}

// 打包原始头像数据（格式：[userId长度(2B)][userId][图片数据]）
QByteArray packRawAvatar(const QString &userId, const QByteArray &imageData)
{
    QByteArray avatarData;
    QByteArray userIdBytes = userId.toUtf8();

    // 写入 userId 长度 (大端序 2字节)
    avatarData.append(static_cast<char>((userIdBytes.size() >> 8) & 0xFF));
    avatarData.append(static_cast<char>(userIdBytes.size() & 0xFF));

    // 写入 userId
    avatarData.append(userIdBytes);

    // 写入图片原始数据
    avatarData.append(imageData);

    // 使用 MSG_TYPE_RAW_AVATAR 类型打包
    return packTypedMessage(MSG_TYPE_RAW_AVATAR, avatarData);
}

// 带类型标识的解包函数
bool unpackTypedMessage(QByteArray &buffer, uint8_t &msgType, QByteArray &body)
{
    QByteArray payload;
    uint16_t crc;

    if (!unpackMessage(buffer, payload, crc)) {
        return false;
    }

    if (payload.isEmpty()) {
        return false;
    }

    // 第一个字节是消息类型
    msgType = static_cast<uint8_t>(payload[0]);
    body = payload.mid(1);

    return true;
}