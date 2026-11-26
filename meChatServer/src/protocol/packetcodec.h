#ifndef MECHAT_PACKETCODEC_H
#define MECHAT_PACKETCODEC_H

#include <QByteArray>
#include <QList>
#include <cstdint>

#include "message.pb.h"

class PacketCodec
{
public:
    static constexpr uint16_t MagicNumber = 0xABCD;
    static constexpr int HeaderSize = 8;
    static constexpr uint32_t MaxPayloadSize = 10 * 1024 * 1024;

    QByteArray pack(const mechat::Packet &packet) const;
    QList<mechat::Packet> unpack(const QByteArray &data);

private:
    QByteArray m_buffer;

    static uint16_t calculateCrc16(const QByteArray &data);
    static uint16_t readUint16(const QByteArray &data, int offset);
    static uint32_t readUint32(const QByteArray &data, int offset);
    static void appendUint16(QByteArray &data, uint16_t value);
    static void appendUint32(QByteArray &data, uint32_t value);
};

#endif
