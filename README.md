# meChat

基于 Qt / C++ 开发的跨平台即时通讯系统（C/S 架构）。客户端运行于 Windows 桌面，服务端部署在 Linux（可运行于 Arm 设备），两端通过 **TCP 长连接 + 自定义二进制帧 + Protobuf** 完成登录注册、好友管理、实时私聊、离线消息、心跳保活和头像传输。

> 本仓库只是把客户端与服务端两个项目整合到一起，但是后面只维护当前项目，方便联调与阅读。
> 客户端原仓库：<https://github.com/Voyager-08/meChatClient>

- 客户端：C++17 · Qt 6 · QWidget · Model/View · SQLite
- 服务端：C++17 · Qt 5 · QTcpServer · SQLite · 单线程事件驱动
- 通信：TCP 长连接，8 字节定长包头（Magic + 长度 + CRC16），包体为 Protobuf `Packet`

## 目录

- [功能特性](#功能特性)
- [系统架构](#系统架构)
- [目录结构](#目录结构)
- [技术栈](#技术栈)
- [通信协议](#通信协议)
- [快速开始](#快速开始)
- [配置项](#配置项)
- [数据库设计](#数据库设计)
- [已知限制与后续计划](#已知限制与后续计划)
- [相关文档](#相关文档)
- [许可证](#许可证)

## 功能特性

### 客户端

- 账号注册、登录，登录历史保存在本地
- 联系人列表、好友搜索 / 添加 / 删除、好友备注
- 一对一实时聊天，消息气泡、头像与时间戳由 Delegate 自绘
- 本地消息持久化（SQLite），登录后由子线程批量加载用户资料、好友和历史消息
- 30 秒心跳保活，断线后 2 秒自动重连
- 头像上传与展示（支持默认头像兜底）
- 采用 Composition Root + EventBus，网络层与数据库层运行在独立线程，UI 线程不阻塞

### 服务端

- 账号注册、登录鉴权、用户资料查询
- 在线用户 `userId <-> socket` 双向索引，支持消息路由转发
- 好友列表加载、按 ID / 昵称模糊搜索、添加 / 删除好友
- 消息入库；接收方离线时写入离线消息表，上线后补发并删除
- 头像数据接收与下发
- 心跳响应，连接断开后清理在线索引

## 系统架构

```
┌────────────────────────────── 客户端 (Qt 6 / C++) ──────────────────────────────┐
│                                                                                │
│   UI 层（登录 / 主窗口 / 聊天）  <──>  EventBus（纯信号中介）  <──>  服务层       │
│   Model/View + Delegate                          │                    │          │
│                                                  │          ┌─────────┴────────┐ │
│                                                  │          │ NetworkManager   │ │
│                                                  │          │ PacketCodec      │ │  <- 网络子线程
│                                                  │          └─────────┬────────┘ │
│                                                  │          ┌─────────┴────────┐ │
│                                                  │          │ DatabaseManager  │ │
│                                                  │          │ SQLite 本地缓存  │ │  <- 数据子线程
│                                                  │          └──────────────────┘ │
└──────────────────────────────────────────────────┼──────────────────────────────┘
                                                   │ TCP 长连接（二进制协议 + Protobuf）
                                                   ▼
┌───────────────────────────── 服务端 (Qt 5 / QTcpServer) ─────────────────────────┐
│  incomingConnection -> userId/socket 双向索引 -> 消息路由 / 离线暂存 / 状态广播   │
│  心跳响应  |  头像接收与下发  |  SQLite 持久化  |  断连清理                       │
└─────────────────────────────────────────────────────────────────────────────────┘
```

客户端以 `main.cpp` 作为 Composition Root 统一创建 `EventBus`、`NetworkManager`、`DatabaseManager`，通过构造函数注入 `MainWindow`；UI 只发信号给 EventBus，由 EventBus 转发到子线程中的网络 / 数据库模块，结果再经 EventBus 回到 UI。

## 目录结构

```
mechat/
├── CMakeLists.txt                 # 按模块配置客户端、服务端和测试
├── CMakePresets.json              # Windows / Linux 的 Debug、Release 和 CTest
├── vcpkg.json                     # Protobuf 依赖和固定的 vcpkg 基线
├── cmake/                         # vcpkg 初始化和目标级编译配置
├── common/protocol/               # 唯一的 message.proto 和 meChat::Protocol
├── scripts/                       # 环境检查和发布打包
├── tests/                         # 协议字节、TCP 帧和 CRC 验证
├── meChatClient/                  # Qt 6 客户端
│   ├── src/
│   │   ├── core/                 # 登录、主窗口、聊天、消息气泡
│   │   ├── event/                # EventBus 信号中介
│   │   ├── network/              # TCP 通信、Packet 编解码
│   │   ├── sql/                  # 本地 SQLite 持久化
│   │   ├── modelView/            # Model + Delegate
│   │   └── custom/               # 自定义控件与数据结构
│   ├── images/                   # 图标、默认头像、用户头像
│   ├── Data/loginInfo/           # 登录历史
│   ├── sqlite/                   # 本地数据库文件
│   ├── .vscode/                  # 本工程的编辑器配置（任务 / 调试 / IntelliSense）
│   ├── scripts/build.ps1         # 环境检查、构建与运行
│   ├── AGENTS.md                 # 面向 AI 编码代理的工程约定
│   └── CMakeLists.txt
├── meChatServer/                 # Linux / Windows 服务端（Qt 5）
│   ├── src/
│   │   ├── main.cpp              # 入口，监听 6452
│   │   ├── chatserver.*          # 连接管理、消息分发
│   │   ├── database.*            # SQLite 连接
│   │   └── protocol.*            # 二进制帧打包 / 解包、CRC16
│   ├── CMakeLists.txt
│   └── make.sh                   # Linux 一键构建并启动
├── .gitignore
└── README.md
```

## 技术栈

| 维度 | 客户端 | 服务端 |
|---|---|---|
| 语言标准 | C++17 | C++17 |
| 框架 | Qt 6（Core / Widgets / Sql / Network） | Qt 5（Core / Network / Sql） |
| 构建 | CMake 3.24+ | CMake 3.24+ |
| 序列化 | Protobuf（proto3） | Protobuf（proto3） |
| 存储 | SQLite（本地缓存） | SQLite（服务端数据） |
| 网络 | QTcpSocket | QTcpServer / QTcpSocket |
| 架构 | Composition Root + EventBus + Model/View | 单线程事件循环 + 双向索引 |

## 通信协议

### 帧格式

每个应用层数据包 = **8 字节定长包头 + 变长包体**：

| 字段 | 长度 | 说明 |
|---|---|---|
| MagicNum | 2 字节，大端 | 固定 `0xABCD`，用于识别协议与断帧重同步 |
| PayloadLen | 4 字节，大端 | 包体字节数，最大 `10 MB`（`MAX_PAYLOAD_SIZE`） |
| CRC16 | 2 字节，大端 | 对包体计算的 CRC16/Modbus（初值 `0xFFFF`，多项式 `0xA001`） |
| Body | N 字节 | 序列化后的 `mechat.Packet` |

解包时维护累积缓冲区：缓冲区不足一帧则保留等待下次 `readyRead`，从而正确处理 TCP 粘包 / 半包；Magic 不匹配时逐字节滑动重新同步，CRC 校验失败则丢弃当前帧。

### 消息类型

| 值 | 类型 | 方向 | 说明 |
|---|---|---|---|
| 1 | `MESSAGE` | C <-> S | 聊天消息 |
| 2 / 3 | `LOGIN_REQUEST` / `LOGIN_RESULT` | C -> S / S -> C | 登录 |
| 4 / 5 | `REGISTER_REQUEST` / `REGISTER_RESULT` | C -> S / S -> C | 注册 |
| 6 / 7 | `USER_INFO_REQUEST` / `USER_INFO` | C -> S / S -> C | 用户资料 |
| 8 / 9 | `FRIEND_LIST_REQUEST` / `FRIEND_LIST` | C -> S / S -> C | 好友列表 |
| 10 / 11 | `HEARTBEAT` / `HEARTBEAT_RESPONSE` | C -> S / S -> C | 心跳 |
| 12 / 13 | `SEARCH_FRIEND` / `SEARCH_FRIEND_LIST` | C -> S / S -> C | 好友搜索 |
| 14 / 15 | `ADD_FRIEND` / `ADD_FRIEND_RESULT` | C -> S / S -> C | 添加好友 |
| 16 / 17 | `DELETE_FRIEND` / `DELETE_FRIEND_RESULT` | C -> S / S -> C | 删除好友 |
| 18 | `USER_STATUS` | C -> S / S -> C | 在线状态变更 |
| 19 / 20 | `AVATAR_REQUEST` / `AVATAR_DATA` | C -> S / S -> C | 头像请求与头像数据 |
| 21 | `OFFLINE_MESSAGE` | S -> C | 离线消息补发 |
| 22 | `LOGOUT_REQUEST` | C -> S | 退出登录（协议已定义，服务端暂未处理） |

完整字段定义位于：

双方共用 [common/protocol/message.proto](common/protocol/message.proto)。构建时由所选依赖包中的宿主机 `protoc` 生成 C++ 源码，并通过 `meChat::Protocol` 链接。保留客户端的 `LOGOUT_REQUEST = 22` 和 `logout_request = 23`，服务端仍按原有行为处理断连。

### 典型登录流程

1. 客户端连接 `MECHAT_SERVER_HOST:MECHAT_SERVER_PORT`。
2. 发送 `LOGIN_REQUEST`（`user_id`、`password`）。
3. 服务端查询 `users` 表校验，成功后将 `userId <-> socket` 写入双向索引。
4. 服务端返回 `LOGIN_RESULT`，随后下发该用户头像。
5. 客户端登录成功后发送 `FRIEND_LIST_REQUEST`，服务端返回 `FRIEND_LIST` 并补发离线消息。

## 快速开始

所有预设从仓库根目录运行。准备 Git、CMake 3.24+、Ninja、支持 C++17 的编译器，以及待构建模块对应的 Qt SDK 和 SQLite 驱动。初始化脚本检查工具并使用当前进程的环境变量。Qt SDK 通过现有安装和系统包管理器准备。

| 目标 | 编译器和 Qt | Configure / Build / Test 预设 |
|---|---|---|
| Windows 客户端 | MSVC 2022 x64 + Qt 6.12.1 MSVC x64 | `windows-client-debug`、`windows-client-release` |
| Windows 服务端 | MSVC 2022 x64 + Qt 5 MSVC x64 | `windows-server-debug`、`windows-server-release` |
| Linux 服务端 | GCC + Qt 5 Core / Network / Sql | `linux-server-debug`、`linux-server-release` |

Windows 预设输出到 `build/msvc2022/<preset>/bin/`，Linux 预设输出到 `build/<preset>/bin/`。两侧均启用 CTest。打开 `CMakePresets.json` 可查看预设选项。手工配置可使用 `MECHAT_BUILD_CLIENT`、`MECHAT_BUILD_SERVER`、`MECHAT_BUILD_TESTS` 和 `MECHAT_USE_VCPKG`。只启用 Tests 可以独立构建纯 Protobuf 测试，无需 Qt。

### Windows 客户端与 CLion

1. 安装 CLion、Git、Visual Studio 2022 或 Build Tools 的「使用 C++ 的桌面开发」工作负载（v143 x64、Windows SDK）以及 Qt 官方 **6.12.1 MSVC 2022 64-bit** SDK。
2. 在 CLion 的 **Settings → Build, Execution, Deployment → Toolchains** 中选择 Visual Studio 2022，架构选 amd64（x64），CMake、Ninja 和 LLDB 都选 Bundled。Windows 不支持 MinGW。
3. 打开仓库根目录。在 **CMake** 中启用 `windows-client-debug` 或 `windows-client-release`，绑定上述工具链并指定 `Qt6_ROOT`。也可复制 [CMakeUserPresets.json.example](CMakeUserPresets.json.example) 为本机的 `CMakeUserPresets.json`，修改 SDK 路径并启用相应的本机预设。选择 `meChatClient`，工作目录用对应构建目录的 `bin/`。
4. 重载后查看以 `meChat` 开头的配置输出。切换工具链或 SDK 后使用 **Reset Cache and Reload Project** 或脚本的 `-Fresh`。保留 `.deps/binary-cache`，清理构建目录前先备份程序写入的 SQLite、登录记录和头像。

Windows 服务端用独立的 `windows-server-*` 预设与 `Qt5_ROOT`。客户端预设只查找 Qt 6。Debug 使用 /MDd，Release 使用 /MD。

在仓库根目录的 PowerShell 中执行环境检查、构建与测试。脚本会激活 VS 2022 x64 并调用同一套 CLion 的 CMake、Ninja 和 CTest。

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts/bootstrap.ps1
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts/bootstrap.ps1 -Config Debug -Test
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts/bootstrap.ps1 -Config Release -Test
```

脚本按 `-ClionHome`、`CLION_HOME`、运行中的 CLion、Program Files 下的 JetBrains 安装目录依次定位 IDE。Qt 按 `-QtSdk`、`Qt6_ROOT`、系统盘 Qt 标准安装目录依次定位。自定义路径只写入本机配置。可用 `-Configure` 单独配置，`-Build` 构建，`-Run` 构建并启动。仅当前进程及其子进程使用调整后的 PATH。

Windows CI 从运行器解析 CMake 和 Ninja 的绝对路径，并使用同目录下的 CTest。手工使用独立 CMake 时须在 x64 开发环境中显式传入 `-DCMAKE_MAKE_PROGRAM:FILEPATH=<Ninja 绝对路径>`。项目不会从 PATH 自动替换已选工具。

客户端默认连接 `127.0.0.1:6452`。通过环境变量 `MECHAT_SERVER_HOST` 和 `MECHAT_SERVER_PORT` 指定其他服务端。SQLite、登录历史和头像相对客户端工作目录保存。

### Linux 服务端

以 Debian / Ubuntu 为例，先准备编译器、Qt 5 和 SQLite 工具：

```bash
sudo apt-get install git build-essential cmake ninja-build qtbase5-dev libqt5sql5-sqlite sqlite3
bash scripts/bootstrap.sh
cmake --preset linux-server-release
cmake --build --preset linux-server-release
ctest --preset linux-server-release
```

首次运行前准备数据库，在 `bin/` 内启动服务端。初始化脚本使用 `CREATE TABLE IF NOT EXISTS`，可重复执行。

```bash
build_dir=build/linux-server-release
mkdir -p "$build_dir/sql/sqlite"
sqlite3 "$build_dir/sql/sqlite/mechat.sqlite" < meChatServer/schema.sql
(cd "$build_dir/bin" && ./meChatServer)
```

默认监听 TCP 6452。头像存放在服务端工作目录的 `images/avatar/`。迁移已有实例时保留原数据库和头像目录，按上述相对路径放置。Windows 服务端同样从对应预设的 `bin/` 启动，数据库位于同级的 `sql/sqlite/` 下。

Linux 发布包面向 Ubuntu 24.04 x64，包含 Qt 5、SQLite 插件和从构建环境收集的应用运行库。glibc 和动态链接器由目标系统提供。解包后在包根目录执行：

```bash
sqlite3 sql/sqlite/mechat.sqlite < schema.sql
bash run.sh
```

Windows Release 包包含程序、Qt 平台与 SQLite 插件、Protobuf 运行库及 MSVC v143 x64 可再发行运行库。打包时解析可执行文件和插件的 DLL 依赖，缺失依赖会使打包失败。客户端资源已编入可执行文件。

### vcpkg 和缓存

默认 Manifest 构建使用 [vcpkg 2024.05.24](https://github.com/microsoft/vcpkg/tree/01f602195983451bc83e72f4214af2cbc495aa94) 的基线，解析到 Protobuf 3.21.12#3。这个版本可用 C++17 构建，且可以使用同一套包提供的代码生成器和运行库。测试只使用 CTest 和现有依赖。Qt 由各自 SDK 提供，客户端与服务端的 Qt 主版本独立。

- Windows 使用 `.deps/vcpkg`，忽略 VS 自动注入的环境变量 `VCPKG_ROOT`。首次配置按 `vcpkg.json` 中的提交初始化，后续检查 Git 提交与工具版本。用 `-DVCPKG_ROOT` 指定的已有仓库也须匹配该版本。Linux 可继续使用外部工具链、环境变量或系统依赖模式。
- 首次下载需要访问 GitHub 和依赖源。可用 `-DMECHAT_VCPKG_AUTO_BOOTSTRAP=OFF` 禁止自动初始化。vcpkg 内部可能选用 VS 提供的 Ninja，实际路径见 `.deps/vcpkg/buildtrees/<包名>/` 下的 CMake 缓存与构建日志。项目不设置 `VCPKG_FORCE_SYSTEM_BINARIES`。
- Windows 宿主和目标均使用 `x64-windows`，Linux GCC 均使用 `x64-linux`。Windows 的 Protobuf 头文件、库和宿主 `protoc` 均由 vcpkg Manifest 提供。禁止向 MSVC 构建引入其他 ABI 的二进制包。
- 已安装依赖保留在各构建目录的 `vcpkg_installed/`。兼容的二进制包单独缓存于 `.deps/binary-cache/`，构建目录重建后可以恢复。缓存按 vcpkg ABI 匹配。
- 可在启动 CMake 前设置 `VCPKG_BINARY_SOURCES` 自定义缓存来源。例如共享目录值可用 `clear;files,<共享目录>,readwrite`。该变量存在时完整采用用户配置。无匹配二进制包时从源码构建。离线可复用现有安装，也可通过本地缓存恢复兼容依赖。

### 预装系统依赖模式

CI 只构建 Windows 客户端、Windows 服务端和 Linux 服务端的 Release 版本。Windows CI 使用 vcpkg Manifest，Linux CI 使用 Debian 系系统包。选择系统包模式时额外安装 `libprotobuf-dev` 和 `protobuf-compiler`。

```bash
cmake --preset linux-server-release -B build/linux-server-release-system -DMECHAT_USE_VCPKG=OFF
cmake --build build/linux-server-release-system
ctest --test-dir build/linux-server-release-system --output-on-failure --no-tests=error
```

系统模式优先使用 Protobuf 自带的 CMake Config。旧发行版可用 CMake 的 FindProtobuf，并检查头文件、库和 `protoc` 的来源及版本。必要时用 `Protobuf_ROOT` 或 `PROTOBUF_ROOT` 指定完整 SDK。切换依赖模式、编译器或 triplet 时使用新的构建目录。Linux 上已有系统依赖时，旧的模块目录 CMake 入口仍可独立构建。

## 配置项

| 配置 | 位置 | 默认值 |
|---|---|---|
| 服务端监听端口 | `meChatServer/src/main.cpp` | `6452` |
| 服务端数据库 | `meChatServer/src/chatserver.cpp` | `../sql/sqlite/mechat.sqlite`（相对工作目录） |
| 服务端头像目录 | `meChatServer/src/chatserver.cpp` | `./images/avatar/{userId}.png`（相对工作目录，写入时自动创建目录） |
| 客户端服务器地址 | 环境变量 `MECHAT_SERVER_HOST` | `127.0.0.1` |
| 客户端服务器端口 | 环境变量 `MECHAT_SERVER_PORT` | `6452` |
| 客户端本地数据库 | `<当前工作目录>/sqlite/mechat.sqlite` | 自动创建表 |
| 客户端登录历史 | `<当前工作目录>/Data/loginInfo/userHistory.txt` | 自动创建文件 |
| 客户端头像目录 | `<当前工作目录>/images/avatar/` | 需提前存在 |

## 数据库设计

### 服务端

上文的四张表：`users`（账号、昵称、密码、资料）、`friendships`（好友关系与备注）、`messages`（聊天记录）、`offline_messages`（离线消息暂存）。SQLite 标识符大小写不敏感，代码中存在 `user_Id` / `user_id` 两种写法，均可正常工作。

### 客户端

客户端同样使用 SQLite 做本地缓存，启动时自动建表：

- `users`：本机已知用户资料
- `friendships`：好友关系与备注
- `messages`：聊天记录（含 `is_read` 已读标记）

## 已知限制与后续计划

- **密码明文存储**：服务端当前直接保存明文密码，生产环境应改为加盐哈希（如 Argon2 / bcrypt）。
- **退出登录未处理**：`LOGOUT_REQUEST` 已在协议中定义，服务端分发逻辑暂未实现，目前依赖断开连接清理在线状态。
- **在线状态上报**：服务端 `USER_STATUS` 广播已实现，但客户端尚未主动上报状态，实际在线状态以登录 / 断连为准。
- **文件传输未接入**：客户端“朋友圈 / 收藏”为界面占位，普通文件发送信号未连接到网络层；头像上传已实现。
- **离线消息无 ACK**：拉取好友列表时一次性补发并立即删除，若客户端中途断开可能丢消息，后续可加入序列号与确认重传。
- **明文 TCP**：当前未启用 TLS，公网部署需自行加一层安全通道。
- **两端 Qt 版本不同**：客户端 Qt 6、服务端 Qt 5，需分别准备构建环境。

## 相关文档

- 客户端架构与实现细节：[`meChatClient/README.md`](meChatClient/README.md)
- 面向 AI 编码代理的工程约定（构建 / 运行 / 架构约束）：[`meChatClient/AGENTS.md`](meChatClient/AGENTS.md)
- 客户端项目介绍与面试要点：[`meChatClient/PROJECT_INTRO.md`](meChatClient/PROJECT_INTRO.md)
- 服务端构建与配置：[`meChatServer/README.md`](meChatServer/README.md)

## 许可证

本项目仅供学习与参考使用。
