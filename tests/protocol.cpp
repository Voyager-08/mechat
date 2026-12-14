#include "wire_fixture.h"

int main()
{
    using namespace wire_fixture;

    if (loginPacket().SerializeAsString() != loginPayload)
        return failure("Login serialization changed from the legacy wire format");

    mechat::Packet packet;
    if (!packet.ParseFromArray(loginPayload.data(), static_cast<int>(loginPayload.size()))
        || !isLogin(packet))
        return failure("Cannot decode the legacy login packet");

    constexpr char logout[] = "\x08\x16\xba\x01\x07\x0a\x05" "alice";
    if (!packet.ParseFromArray(logout, sizeof(logout) - 1)
        || packet.type() != mechat::LOGOUT_REQUEST
        || !packet.has_logout_request() || packet.logout_request().user_id() != "alice"
        || packet.SerializeAsString() != std::string_view(logout, sizeof(logout) - 1))
        return failure("The client-only logout field no longer retains its wire format");

    return 0;
}
