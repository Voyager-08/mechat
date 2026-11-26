#include "packetcodec.h"

#include <QDebug>

QByteArray PacketCodec::pack(const mechat::Packet &packet) const
{
    std::string serialized;
    if (!packet.SerializeToString(&serialized) || serialized.empty()
        || serialized.size() > MaxPayloadSize) {
        qWarning() << "Cannot serialize packet or payload exceeds the protocol limit";
        return {};
    }

    const QByteArray body(serialized.data(), static_cast<int>(serialized.size()));
    QByteArray frame;
    frame.reserve(HeaderSize + body.size());
    appendUint16(frame, MagicNumber);
    appendUint32(frame, static_cast<uint32_t>(body.size()));
    appendUint16(frame, calculateCrc16(body));
    frame.append(body);
    return frame;
}

QList<mechat::Packet> PacketCodec::unpack(const QByteArray &data)
{
    QList<mechat::Packet> packets;
    m_buffer.append(data);

    while (m_buffer.size() >= HeaderSize) {
        if (readUint16(m_buffer, 0) != MagicNumber) {
            m_buffer.remove(0, 1);
            continue;
        }

        const uint32_t payloadSize = readUint32(m_buffer, 2);
        if (payloadSize == 0 || payloadSize > MaxPayloadSize) {
            qWarning() << "Invalid protocol payload length:" << payloadSize;
            m_buffer.remove(0, 1);
            continue;
        }

        const int frameSize = HeaderSize + static_cast<int>(payloadSize);
        if (m_buffer.size() < frameSize)
            break;

        const QByteArray body = m_buffer.mid(HeaderSize, static_cast<int>(payloadSize));
        const uint16_t expectedCrc = readUint16(m_buffer, 6);
        m_buffer.remove(0, frameSize);
        if (calculateCrc16(body) != expectedCrc) {
            qWarning() << "Discarded packet with invalid CRC16";
            continue;
        }

        mechat::Packet packet;
        if (!packet.ParseFromArray(body.constData(), body.size())) {
            qWarning() << "Discarded malformed Protobuf packet";
            continue;
        }
        packets.append(std::move(packet));
    }

    return packets;
}

uint16_t PacketCodec::calculateCrc16(const QByteArray &data)
{
    uint16_t crc = 0xFFFF;
    for (unsigned char byte : data) {
        crc ^= byte;
        for (int bit = 0; bit < 8; ++bit)
            crc = (crc & 1) ? static_cast<uint16_t>((crc >> 1) ^ 0xA001)
                            : static_cast<uint16_t>(crc >> 1);
    }
    return crc;
}

uint16_t PacketCodec::readUint16(const QByteArray &data, int offset)
{
    return (static_cast<uint16_t>(static_cast<unsigned char>(data.at(offset))) << 8)
           | static_cast<uint16_t>(static_cast<unsigned char>(data.at(offset + 1)));
}

uint32_t PacketCodec::readUint32(const QByteArray &data, int offset)
{
    return (static_cast<uint32_t>(static_cast<unsigned char>(data.at(offset))) << 24)
           | (static_cast<uint32_t>(static_cast<unsigned char>(data.at(offset + 1))) << 16)
           | (static_cast<uint32_t>(static_cast<unsigned char>(data.at(offset + 2))) << 8)
           | static_cast<uint32_t>(static_cast<unsigned char>(data.at(offset + 3)));
}

void PacketCodec::appendUint16(QByteArray &data, uint16_t value)
{
    data.append(static_cast<char>(value >> 8));
    data.append(static_cast<char>(value & 0xFF));
}

void PacketCodec::appendUint32(QByteArray &data, uint32_t value)
{
    data.append(static_cast<char>(value >> 24));
    data.append(static_cast<char>((value >> 16) & 0xFF));
    data.append(static_cast<char>((value >> 8) & 0xFF));
    data.append(static_cast<char>(value & 0xFF));
}
