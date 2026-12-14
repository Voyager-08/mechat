#pragma once

#include "message.pb.h"

#include <iostream>
#include <string>
#include <string_view>

namespace wire_fixture {

// Captured from the pre-merge schema, with a CRC16/Modbus header.
inline constexpr char loginFrame[] =
    "\xab\xcd\x00\x00\x00\x11\x4c\xa0"
    "\x08\x02\x1a\x0d\x0a\x05" "alice" "\x12\x04" "test";
inline constexpr std::string_view loginPayload{loginFrame + 8, sizeof(loginFrame) - 9};

inline mechat::Packet loginPacket()
{
    mechat::Packet packet;
    packet.set_type(mechat::LOGIN_REQUEST);
    packet.mutable_login_request()->set_user_id("alice");
    packet.mutable_login_request()->set_password("test");
    return packet;
}

inline bool isLogin(const mechat::Packet &packet)
{
    return packet.type() == mechat::LOGIN_REQUEST && packet.has_login_request()
        && packet.login_request().user_id() == "alice"
        && packet.login_request().password() == "test";
}

inline int failure(const char *message)
{
    std::cerr << message << '\n';
    return 1;
}

} // namespace wire_fixture
