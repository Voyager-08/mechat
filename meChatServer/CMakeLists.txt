cmake_minimum_required(VERSION 3.24)

# Keep the standalone system-package build and its existing executable layout.
if(CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    if(CMAKE_HOST_WIN32)
        message(FATAL_ERROR "Open the repository root and select a windows-* preset for MSVC and vcpkg.")
    endif()
    project(meChatServer LANGUAGES CXX)
    set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
    include(../cmake/MeChatTargets.cmake)
    add_subdirectory(../common/protocol common/protocol)
else()
    set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
endif()

if(NOT WIN32 AND NOT MECHAT_BUILD_CLIENT AND NOT DEFINED Qt5_ROOT AND NOT DEFINED ENV{Qt5_ROOT} AND
   NOT "$ENV{QTDIR}" STREQUAL "")
    set(Qt5_ROOT "$ENV{QTDIR}")
endif()
find_package(Qt5 REQUIRED COMPONENTS Core Network Sql)
mechat_check_qt_abi(Qt5::Core Qt5::Network Qt5::Sql)

add_executable(meChatServer
    src/main.cpp
    src/chatserver.cpp
    src/chatserver.h
    src/database.cpp
    src/database.h
    src/protocol.cpp
    src/protocol.h
)
set_target_properties(meChatServer PROPERTIES AUTOMOC ON)
target_link_libraries(meChatServer PRIVATE meChat::Protocol Qt5::Core Qt5::Network Qt5::Sql)
mechat_cxx_target(meChatServer)
mechat_stage_windows_qt(meChatServer Qt5::Core)
install(TARGETS meChatServer RUNTIME DESTINATION bin COMPONENT mechat-server)

if(MECHAT_BUILD_TESTS)
    add_executable(mechat_server_frames ../tests/server_frames.cpp src/protocol.cpp)
    target_include_directories(mechat_server_frames PRIVATE src)
    target_link_libraries(mechat_server_frames PRIVATE meChat::Protocol Qt5::Core)
    mechat_cxx_target(mechat_server_frames)
    add_test(NAME server.frames COMMAND mechat_server_frames)
    if(WIN32)
        set_tests_properties(server.frames PROPERTIES ENVIRONMENT_MODIFICATION
            "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt5::Core>")
    endif()
endif()
