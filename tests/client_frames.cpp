#include "packetcodec.h"
#include "wire_fixture.h"

int main()
{
    using namespace wire_fixture;
    const QByteArray frame(loginFrame, sizeof(loginFrame) - 1);
    PacketCodec codec;

    if (codec.pack(loginPacket()) != frame)
        return failure("Client changed the login frame header, body or CRC");

    if (!codec.unpack(frame.left(3)).isEmpty())
        return failure("Client accepted a partial header");
    const auto packets = codec.unpack(frame.mid(3) + frame);
    if (packets.size() != 2 || !isLogin(packets.front()) || !isLogin(packets.back()))
        return failure("Client did not reassemble the split and concatenated frames");

    QByteArray corrupt = frame;
    corrupt[6] = static_cast<char>(corrupt.at(6) ^ 1);
    const auto recovered = codec.unpack(corrupt + frame);
    if (recovered.size() != 1 || !isLogin(recovered.front()))
        return failure("Client accepted a bad CRC or lost the following frame");

    return 0;
}
