#include "protocol.h"
#include "wire_fixture.h"

int main()
{
    using namespace wire_fixture;
    const QByteArray frame(loginFrame, sizeof(loginFrame) - 1);
    const auto payload = loginPacket().SerializeAsString();

    if (packMessage(QByteArray(payload.data(), static_cast<int>(payload.size()))) != frame)
        return failure("Server changed the login frame header, body or CRC");

    QByteArray buffer = frame.left(3);
    QByteArray body;
    uint16_t crc = 0;
    if (unpackMessage(buffer, body, crc) || buffer != frame.left(3))
        return failure("Server consumed a partial header");

    QByteArray corrupt = frame;
    corrupt[6] = static_cast<char>(corrupt.at(6) ^ 1);
    buffer.append(frame.mid(3) + corrupt + frame);
    for (int i = 0; i < 2; ++i) {
        mechat::Packet packet;
        if (!unpackMessage(buffer, body, crc) || crc != 0x4CA0
            || !packet.ParseFromArray(body.data(), body.size()) || !isLogin(packet))
            return failure("Server did not reassemble valid frames across a bad CRC");
    }
    if (!buffer.isEmpty())
        return failure("Server left unread frame bytes");

    return 0;
}
