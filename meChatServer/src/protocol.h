#ifndef PROTOCOL_H
#define PROTOCOL_H

#include <QByteArray>
#include <cstdint>

// 二进制协议格式：
// +----------+------------+---------+---------+
// | MagicNum | PayloadLen |  CRC16  |  Body   |
// | 2 bytes  |  4 bytes   | 2 bytes | N bytes |
// +----------+------------+---------+---------+

constexpr uint16_t MAGIC_NUM = 0xABCD;
constexpr int HEADER_SIZE = 8; // 2 + 4 + 2
constexpr uint32_t MAX_PAYLOAD_SIZE = 10 * 1024 * 1024; // 10MB 上限

// 消息类型标识（用于区分 Protobuf 和原始数据）
constexpr uint8_t MSG_TYPE_PROTOBUF = 0x01;
constexpr uint8_t MSG_TYPE_RAW_AVATAR = 0x02;

// CRC16 计算函数
uint16_t calculateCRC16(const QByteArray &data);

// 打包函数：将 Protobuf 数据封装成二进制协议
QByteArray packMessage(const QByteArray &protobufData);

// 解包函数：从缓冲区中提取完整的消息
// 返回 true 表示成功解包，false 表示数据不足
bool unpackMessage(QByteArray &buffer, QByteArray &body, uint16_t &receivedCRC);

// 带类型标识的打包函数（用于区分 Protobuf 和原始数据）
QByteArray packTypedMessage(uint8_t msgType, const QByteArray &data);

// 打包原始头像数据（格式：[userId长度(2B)][userId][图片数据]）
QByteArray packRawAvatar(const QString &userId, const QByteArray &imageData);

// 带类型标识的解包函数
// 返回 true 表示成功解包，msgType 返回消息类型
bool unpackTypedMessage(QByteArray &buffer, uint8_t &msgType, QByteArray &body);

// 数据包编解码器
class PacketCodec {
public:
    // 打包原始数据（用于头像等大文件，不使用 Protobuf）
    static QByteArray packRawData(const QByteArray &rawData);

    // 解包原始数据（与 packRawData 对应）
    static bool unpackRawData(QByteArray &buffer, QByteArray &rawData);

private:
    // 辅助函数：写入大端序整数
    static void writeUint16(QByteArray &buf, uint16_t val);
    static void writeUint32(QByteArray &buf, uint32_t val);
    static uint16_t readUint16(const uchar *data);
    static uint32_t readUint32(const uchar *data);
};

#endif // PROTOCOL_H
