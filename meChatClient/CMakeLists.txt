cmake_minimum_required(VERSION 3.16)

# ===================== 依赖定位（换机器不用改文件） =====================
# 约定使用环境变量定位第三方依赖，避免把盘符写死在工程里：
#   QTDIR          Qt 安装目录，例如 C:\Qt\6.12.1\mingw_64
#   PROTOBUF_ROOT  Protobuf 安装目录（包含 include/google/protobuf 与 lib）
#   VCPKG_ROOT     vcpkg 根目录（可选，存在时自动启用其工具链）
if(DEFINED ENV{VCPKG_ROOT} AND EXISTS "$ENV{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake")
    set(CMAKE_TOOLCHAIN_FILE "$ENV{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake"
        CACHE FILEPATH "vcpkg toolchain file")
endif()

if(DEFINED ENV{QTDIR})
    list(APPEND CMAKE_PREFIX_PATH "$ENV{QTDIR}")
endif()
if(DEFINED ENV{PROTOBUF_ROOT})
    list(APPEND CMAKE_PREFIX_PATH "$ENV{PROTOBUF_ROOT}")
endif()

project(meChatClient VERSION 0.1 LANGUAGES CXX)

# 生成 compile_commands.json，供 IDE 做代码补全与跳转
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# 设置默认构建类型为Release
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE "Release" CACHE STRING "Choose the type of build, options are: Debug Release RelWithDebInfo MinSizeRel" FORCE)
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTOUIC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 QUIET COMPONENTS Core Widgets Sql Network)
if(NOT Qt6_FOUND)
    message(FATAL_ERROR
        "未找到 Qt6（需要 Core / Widgets / Sql / Network）。\n"
        "请安装 Qt 6，并让 QTDIR 指向其编译器套件目录，例如：\n"
        "  setx QTDIR \"C:\\Qt\\6.12.1\\mingw_64\"\n"
        "或配置时传入 -DCMAKE_PREFIX_PATH=<Qt 安装目录>。")
endif()

find_package(Protobuf QUIET)
if(NOT Protobuf_FOUND)
    message(FATAL_ERROR
        "未找到 Protobuf（需要 protoc 与 libprotobuf）。\n"
        "安装后把 PROTOBUF_ROOT 指向安装目录，例如：\n"
        "  setx PROTOBUF_ROOT \"C:\\deps\\protobuf\"\n"
        "可选安装方式：\n"
        "  winget install --id Google.Protobuf -e\n"
        "  vcpkg install protobuf:x64-mingw-dynamic  （再设置 VCPKG_ROOT）\n"
        "或配置时传入 -DCMAKE_PREFIX_PATH=<protobuf 安装目录>。")
endif()

# ===================== Protobuf 生成 =====================
set(PROTO_SRC_DIR ${CMAKE_CURRENT_SOURCE_DIR}/src/network)
protobuf_generate_cpp(PROTO_SOURCES PROTO_HEADERS "${PROTO_SRC_DIR}/message.proto")

# === 可执行文件 ===
add_executable(meChatClient
    ${PROTO_SOURCES}
    ${PROTO_HEADERS}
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

# === 包含目录 ===
target_include_directories(meChatClient PRIVATE
    ${CMAKE_SOURCE_DIR}
    ${CMAKE_CURRENT_BINARY_DIR}
    ${Protobuf_INCLUDE_DIRS}
)

# === 链接库 ===
target_link_libraries(meChatClient PRIVATE
    Qt6::Core
    Qt6::Widgets
    Qt6::Sql
    Qt6::Network
)

if(TARGET protobuf::libprotobuf)
    target_link_libraries(meChatClient PRIVATE protobuf::libprotobuf)
else()
    target_link_libraries(meChatClient PRIVATE ${Protobuf_LIBRARIES})
endif()

# === 输出目录：统一放到 <build-dir>/bin 下 ===
# 支持所有配置（Debug/Release/RelWithDebInfo...）
foreach(CONFIG_TYPE DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    string(TOUPPER ${CONFIG_TYPE} UPPER_CONFIG)
    set_target_properties(meChatClient PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY_${UPPER_CONFIG} ${CMAKE_BINARY_DIR}/bin
    )
endforeach()

# === 编译选项 ===
set_target_properties(meChatClient PROPERTIES
    COMPILE_DEFINITIONS_RELEASE "QT_NO_DEBUG_OUTPUT;QT_NO_INFO_OUTPUT;QT_NO_WARNING_OUTPUT;QT_NO_QDEBUG"
)
target_compile_definitions(meChatClient PRIVATE QT_DEPRECATED_WARNINGS)

# 添加MSVC编译选项以支持C++17和解决PDB文件访问错误
if(MSVC)
    target_compile_options(meChatClient PRIVATE /Zc:__cplusplus /permissive- /FS /utf-8)
endif()

# 如果使用MinGW编译器且为Release模式
if(MINGW AND CMAKE_BUILD_TYPE STREQUAL "Release")
    # 设置Windows子系统，不显示控制台窗口
    set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -mwindows")
elseif(MSVC AND CMAKE_BUILD_TYPE STREQUAL "Release")
    # 如果使用MSVC编译器且为Release模式
    set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} /SUBSYSTEM:WINDOWS")
endif()


# 在构建时创建 images/avatar 目录
if(WIN32)
    add_custom_command(TARGET meChatClient POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory
            "$<TARGET_FILE_DIR:meChatClient>/images/avatar"
        COMMENT "Creating images/avatar directory for user avatars"
    )
endif()

# ============ 新增：安全输出当前构建类型（无颜色，兼容所有平台） ============
if(CMAKE_BUILD_TYPE)
    message("")
    message("========================================")
    message("Build Configuration: ${CMAKE_BUILD_TYPE}")
    message("Output Directory   : ${CMAKE_BINARY_DIR}/bin")
    message("Executable Path    : ${CMAKE_BINARY_DIR}/bin/meChatClient${CMAKE_EXECUTABLE_SUFFIX}")
    message("========================================")
    message("")
else()
    # 多配置生成器（如 Visual Studio）
    message("")
    message("========================================")
    message("Multi-config generator detected (e.g., Visual Studio)")
    message("Use 'cmake --build . --config Debug' or '--config Release'")
    message("========================================")
    message("")
endif()