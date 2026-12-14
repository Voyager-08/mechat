cmake_minimum_required(VERSION 3.24)

# Preserve the standalone system-package entry for existing scripts and builds.
if(CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    if(CMAKE_HOST_WIN32)
        message(FATAL_ERROR "Open the repository root and select a windows-* preset for MSVC and vcpkg.")
    endif()
    project(meChatClient LANGUAGES CXX)
    if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
        set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
    endif()
    set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
    include(../cmake/MeChatTargets.cmake)
    add_subdirectory(../common/protocol common/protocol)
endif()

if(NOT WIN32 AND NOT MECHAT_BUILD_SERVER AND NOT DEFINED Qt6_ROOT AND NOT DEFINED ENV{Qt6_ROOT} AND
   NOT "$ENV{QTDIR}" STREQUAL "")
    set(Qt6_ROOT "$ENV{QTDIR}")
endif()
if(WIN32)
    find_package(Qt6 6.12.1 EXACT REQUIRED COMPONENTS Core Widgets Sql Network)
else()
    find_package(Qt6 REQUIRED COMPONENTS Core Widgets Sql Network)
endif()
mechat_check_qt_abi(Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Sql Qt6::Network)

add_executable(meChatClient
    src/main.cpp
    src/core/main/mainwindow.cpp
    src/core/main/mainwindow.h
    src/core/login/loginwindow.cpp
    src/core/login/loginwindow.h
    src/core/login/registerwidget.cpp
    src/core/login/registerwidget.h
    src/core/chat/chatwindow.cpp
    src/core/chat/chatwindow.h
    src/core/chat/chatwindow.ui
    src/core/extra/messagebubble.cpp
    src/core/extra/messagebubble.h
    src/network/networkmanager.cpp
    src/network/networkmanager.h
    src/network/packetcodec.cpp
    src/network/packetcodec.h
    src/sql/databasemanager.h
    src/sql/databasemanager.cpp
    src/sql/database.h
    src/sql/database.cpp
    src/custom/struct.h
    src/custom/meplaintextedit.cpp
    src/custom/meplaintextedit.h
    src/custom/clickablelabel.cpp
    src/custom/clickablelabel.h
    src/modelView/messagemodel.cpp
    src/modelView/messagemodel.h
    src/modelView/contactmodel.cpp
    src/modelView/contactmodel.h
    src/modelView/addcontactmodel.cpp
    src/modelView/addcontactmodel.h
    src/modelView/contactdelegate.cpp
    src/modelView/contactdelegate.h
    src/modelView/addcontactdelegate.cpp
    src/modelView/addcontactdelegate.h
    src/modelView/messagedelegate.cpp
    src/modelView/messagedelegate.h
    src/event/eventbus.cpp
    src/event/eventbus.h
    resources.qrc
)
set_target_properties(meChatClient PROPERTIES
    AUTOMOC ON
    AUTOUIC ON
    AUTORCC ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
    WIN32_EXECUTABLE "$<CONFIG:Release>"
)
target_include_directories(meChatClient PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(meChatClient PRIVATE
    meChat::Protocol Qt6::Core Qt6::Widgets Qt6::Sql Qt6::Network
)
target_compile_definitions(meChatClient PRIVATE
    QT_DEPRECATED_WARNINGS
    "$<$<CONFIG:Release>:QT_NO_DEBUG_OUTPUT;QT_NO_INFO_OUTPUT;QT_NO_WARNING_OUTPUT;QT_NO_QDEBUG>"
)
mechat_cxx_target(meChatClient)
mechat_stage_windows_qt(meChatClient Qt6::Core)

if(WIN32)
    add_custom_command(TARGET meChatClient POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:meChatClient>/images/avatar"
        VERBATIM
    )
endif()

if(MECHAT_BUILD_TESTS)
    add_executable(mechat_client_frames
        ../tests/client_frames.cpp
        src/network/packetcodec.cpp
    )
    target_include_directories(mechat_client_frames PRIVATE src/network)
    target_link_libraries(mechat_client_frames PRIVATE meChat::Protocol Qt6::Core)
    mechat_cxx_target(mechat_client_frames)
    add_test(NAME client.frames COMMAND mechat_client_frames)
    if(WIN32)
        set_tests_properties(client.frames PROPERTIES ENVIRONMENT_MODIFICATION
            "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>")
    endif()
endif()
