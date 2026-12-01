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
├── meChatClient/                 # Windows 客户端（Qt 6）
│   ├── src/
│   │   ├── core/                 # 登录、主窗口、聊天、消息气泡
│   │   ├── event/                # EventBus 信号中介
│   │   ├── network/              # TCP 通信、Packet 编解码、message.proto
│   │   ├── sql/                  # 本地 SQLite 持久化
│   │   ├── modelView/            # Model + Delegate
│   │   └── custom/               # 自定义控件与数据结构
│   ├── images/                   # 图标、默认头像、用户头像
│   ├── Data/loginInfo/           # 登录历史
│   ├── sqlite/                   # 本地数据库文件
│   ├── .vscode/                  # 本工程的编辑器配置（任务 / 调试 / IntelliSense）
│   ├── scripts/build.ps1         # 环境探测、构建、部署、运行脚本
│   ├── AGENTS.md                 # 面向 AI 编码代理的工程约定
│   └── CMakeLists.txt
├── meChatServer/                 # Linux 服务端（Qt 5）
│   ├── src/
│   │   ├── main.cpp              # 入口，监听 6452
│   │   ├── chatserver.*          # 连接管理、消息分发
│   │   ├── database.*            # SQLite 连接
│   │   ├── protocol.*            # 二进制帧打包 / 解包、CRC16
│   │   └── message.proto         # 构建实际使用的 Protobuf 定义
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
| 构建 | CMake 3.16+ | CMake 3.16+ |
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

- 客户端：`meChatClient/src/network/message.proto`
- 服务端：`meChatServer/src/message.proto`（CMake 实际编译此文件）

> 修改协议时两处必须同步并重新构建。

### 典型登录流程

1. 客户端连接 `MECHAT_SERVER_HOST:MECHAT_SERVER_PORT`。
2. 发送 `LOGIN_REQUEST`（`user_id`、`password`）。
3. 服务端查询 `users` 表校验，成功后将 `userId <-> socket` 写入双向索引。
4. 服务端返回 `LOGIN_RESULT`，随后下发该用户头像。
5. 客户端登录成功后发送 `FRIEND_LIST_REQUEST`，服务端返回 `FRIEND_LIST` 并补发离线消息。

## 快速开始

### 服务端（Linux）

依赖（Debian / Ubuntu 示例）：

```bash
sudo apt update
sudo apt install -y build-essential cmake qtbase5-dev libqt5sql5-sqlite \
                    libprotobuf-dev protobuf-compiler
```

初始化数据库与头像目录。服务端按工作目录使用相对路径 `../sql/sqlite/mechat.sqlite`，因此数据库应放在 `meChatServer/sql/sqlite/`：

```bash
cd meChatServer
mkdir -p sql/sqlite images/avatar
sqlite3 sql/sqlite/mechat.sqlite <<'SQL'
CREATE TABLE IF NOT EXISTS users (
    user_Id TEXT PRIMARY KEY,
    user_Nick TEXT,
    password TEXT,
    email TEXT,
    created_at TEXT,
    motto TEXT,
    avatar_path TEXT,
    sex TEXT
);

CREATE TABLE IF NOT EXISTS friendships (
    user_Id TEXT,
    friend_Id TEXT,
    friend_note TEXT,
    PRIMARY KEY (user_Id, friend_Id)
);

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sender_id TEXT,
    receiver_id TEXT,
    comment TEXT,
    message_type TEXT,
    datetime TEXT
);

CREATE TABLE IF NOT EXISTS offline_messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    message_uuid TEXT,
    sender_id TEXT,
    receiver_id TEXT,
    content TEXT,
    message_type TEXT,
    datetime TEXT
);
SQL
```

一键构建并启动（会清空 `build/`）：

```bash
chmod +x make.sh
./make.sh
```

手动构建：

```bash
mkdir -p build && cd build
cmake ..
make -j"$(nproc)"
./meChatServer
```

默认监听 **6452** 端口。若启用了防火墙需放行：

```bash
sudo ufw allow 6452/tcp
```

### 客户端（Windows）

依赖：Qt 6（开发环境为 6.5.3，需 Core、Widgets、Sql、Network 模块）、Protobuf（含 `protoc` 与 C++ runtime）、CMake、MinGW 或 MSVC。

```powershell
cmake -S meChatClient -B meChatClient/build `
      -DCMAKE_PREFIX_PATH="C:\Qt\6.5.3\mingw_64;C:\deps\protobuf"
cmake --build meChatClient/build --config Release
```

发布时补齐 Qt 运行库（含 SQLite 驱动）：

```powershell
windeployqt --release --sql .\meChatClient\build\bin\meChatClient.exe
```

通过环境变量指定服务端地址，并在包含 `images/avatar`、`Data/loginInfo`、`sqlite` 的目录下启动（客户端所有数据路径均相对于当前工作目录）：

```powershell
$env:MECHAT_SERVER_HOST = "192.168.1.100"
$env:MECHAT_SERVER_PORT = "6452"
.\meChatClient\build\bin\meChatClient.exe
```

未设置时默认连接 `127.0.0.1:6452`。

### 在 Trae / VS Code 中开发

构建相关配置都放在 `meChatClient/` 内部（`.vscode/` 与 `scripts/build.ps1`），仓库根目录只保留两个工程和说明：

1. 用 Trae 打开 **`meChatClient` 目录**，按提示安装推荐扩展（C/C++、CMake Tools）。
2. 运行任务 `环境: 写入用户环境变量`：脚本会自动探测 Qt / CMake / Ninja / MinGW / Protobuf，并把 `QTDIR`、`PROTOBUF_ROOT`、`MECHAT_GDB` 及工具目录写入当前用户环境变量，之后重启 Trae 生效。
3. `Ctrl+Shift+B` 运行 `构建: 客户端 (Release)`（含 windeployqt 部署 Qt 运行库）；任务 `运行: 客户端` 直接启动；F5 使用 `调试客户端 (Debug + gdb)` 断点调试。

`powershell -ExecutionPolicy Bypass -File meChatClient/scripts/build.ps1 -ListEnv` 可随时查看依赖探测结果，缺少依赖时会打印对应安装命令。

## 配置项

| 配置 | 位置 | 默认值 |
|---|---|---|
| 服务端监听端口 | `meChatServer/src/main.cpp` | `6452` |
| 服务端数据库 | `meChatServer/src/chatserver.cpp` | `../sql/sqlite/mechat.sqlite` |
| 服务端头像读取 | `meChatServer/src/chatserver.cpp` | `/home/voyager/build/images/avatar/{userId}.png`（硬编码） |
| 服务端头像写入 | `meChatServer/src/chatserver.cpp` | `./images/avatar/{userId}.png` |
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
- **头像路径不一致**：上传头像写入工作目录下的 `./images/avatar/`，但下发时读取硬编码的 `/home/voyager/build/images/avatar/`，部署到其他机器时需改成同一路径。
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
