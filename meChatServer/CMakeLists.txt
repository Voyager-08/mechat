cmake_minimum_required(VERSION 3.16)
project(meChatServer)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

find_package(Qt5 REQUIRED COMPONENTS Core Network Sql)
find_package(Protobuf REQUIRED)

# 生成 Protobuf 文件
set(PROTO_FILES src/message.proto)
protobuf_generate_cpp(PROTO_SRCS PROTO_HDRS ${PROTO_FILES})

add_executable(meChatServer
    src/main.cpp
    src/chatserver.cpp
    src/chatserver.h
    src/database.cpp
    src/database.h
    src/protocol.cpp
    src/protocol.h
    ${PROTO_SRCS}
    ${PROTO_HDRS}
)

target_include_directories(meChatServer PRIVATE ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(meChatServer Qt5::Core Qt5::Network Qt5::Sql protobuf::libprotobuf)