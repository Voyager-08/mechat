# meChatServer

基于 Qt 5 的 TCP 聊天服务器，与 [`../meChatClient`](../meChatClient) 配套。采用 **二进制帧 + Protobuf** 通信，单线程事件循环，SQLite 持久化。

## 功能特性

- **账号**
  - 注册（用户ID + 昵称 + 密码）、登录校验
  - 用户资料查询（昵称、邮箱、注册时间、个性签名、性别）
- **好友**
  - 好友列表加载（附带昵称、备注、签名、邮箱）
  - 按用户ID / 昵称模糊搜索（排除自己与已有好友）
  - 添加、删除好友（单向关系，只影响发起方）
- **消息**
  - 实时私聊转发（在线投递）
  - 接收方离线时写入 `offline_messages`，其登录后拉取好友列表时补发并删除
  - 消息落库到 `messages`
- **连接与状态**
  - 心跳请求响应
  - 断开连接时清理 `socket ↔ userId` 索引
  - 在线状态（`USER_STATUS`）向其他在线用户广播
- **头像**
  - 接收客户端上传的头像（写入本地文件）
  - 登录成功、加载好友列表、添加好友、搜索好友时向客户端下发头像

## 技术栈

| 维度 | 说明 |
|---|---|
| 语言 | C++17 |
| 框架 | Qt 5（Core、Network、Sql） |
| 序列化 | Protobuf（proto3），定义见 `src/message.proto` |
| 存储 | SQLite |
| 构建 | CMake 3.16+ |
| 通信 | TCP 长连接，8 字节包头 + Protobuf 包体 |

## 项目结构

```
meChatServer/
├── src/
│   ├── main.cpp        # 入口：监听 6452 端口
│   ├── chatserver.h    # ChatServer 声明（连接管理与消息分发）
│   ├── chatserver.cpp  # 各消息类型处理、离线消息、头像收发
│   ├── database.h      # SQLite 连接封装
│   ├── database.cpp
│   ├── protocol.h      # 二进制帧常量、CRC16、打包/解包
│   ├── protocol.cpp
│   └── message.proto   # 与客户端同步的协议定义（CMake 编译此文件）
├── CMakeLists.txt
├── make.sh             # Linux 一键构建并启动
└── README.md
```

## 构建与运行

### 环境要求

- Qt 5.x（Core、Network、Sql）
- Protobuf（`protoc` + C++ 运行时库）
- CMake 3.16+、C++17 编译器

Debian / Ubuntu 安装依赖：

```bash
sudo apt update
sudo apt install -y build-essential cmake qtbase5-dev libqt5sql5-sqlite \
                    libprotobuf-dev protobuf-compiler
```

### Linux（推荐）

```bash
cd meChatServer
./make.sh          # 内部会 rm -rf build 后重新配置、编译并启动
```

手动构建：

```bash
mkdir -p build && cd build
cmake .. && make -j"$(nproc)"
./meChatServer
```

### Windows

需要自行准备 Qt 5 与 Protobuf 的同架构构建（客户端用的 Qt 6 不能用于本工程）：

```powershell
cmake -S . -B build -DCMAKE_PREFIX_PATH="C:\Qt\5.15.2\mingw81_64;C:\deps\protobuf"
cmake --build build --config Release
.\build\Release\meChatServer.exe
```

### 运行前必须准备

代码中的路径全部相对于**当前工作目录**，且不会自动创建目录：

| 项 | 路径（相对 cwd） | 说明 |
|---|---|---|
| 数据库 | `../sql/sqlite/mechat.sqlite` | 按 `build/` 为工作目录计算，文件实际放在 `meChatServer/sql/sqlite/` |
| 头像写入 | `./images/avatar/{userId}.png` | 目录必须提前存在，否则保存失败 |
| 头像读取 | `/home/voyager/build/images/avatar/{userId}.png` | **硬编码绝对路径**，换机器必须改 `chatserver.cpp` 中 `sendAvatarToClient` |

初始化目录与数据库：

```bash
cd meChatServer
mkdir -p sql/sqlite images/avatar
# 把下方“数据表结构”里的四条 CREATE TABLE 存成 schema.sql 后执行：
sqlite3 sql/sqlite/mechat.sqlite < schema.sql
```

服务器**不会自动建表**；数据库文件或表缺失时，注册/登录等操作会失败并打印 `Sqlite 查询失败` 日志。

## 配置说明

| 配置 | 位置 | 当前值 |
|---|---|---|
| 监听端口 | `src/main.cpp` | `6452`（硬编码，改代码后重新编译） |
| 监听地址 | `src/main.cpp` | `QHostAddress::Any` |
| 数据库路径 | `src/chatserver.cpp` 构造函数 | `../sql/sqlite/mechat.sqlite` |
| 头像读取路径 | `src/chatserver.cpp` `sendAvatarToClient` | `/home/voyager/build/images/avatar/{userId}.png` |
| 头像写入路径 | `src/chatserver.cpp` `handleAvatarData` | `./images/avatar/{userId}.png` |
| 单帧最大包体 | `src/protocol.h` `MAX_PAYLOAD_SIZE` | 10 MB |

## 数据表结构

```sql
CREATE TABLE users (
    user_Id TEXT PRIMARY KEY,   -- 账号
    user_Nick TEXT,             -- 昵称
    password TEXT,              -- 明文密码（见已知限制）
    email TEXT,
    created_at TEXT,            -- 注册时间（由外部写入，服务端只读）
    motto TEXT,                 -- 个性签名
    avatar_path TEXT,           -- 仅存字段，服务端不使用（头像按 userId 拼路径）
    sex TEXT
);

CREATE TABLE friendships (
    user_Id TEXT,               -- 发起方
    friend_Id TEXT,             -- 好友
    friend_note TEXT,           -- 备注（添加好友时写入的是对方昵称）
    PRIMARY KEY (user_Id, friend_Id)
);

CREATE TABLE messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sender_id TEXT,
    receiver_id TEXT,
    comment TEXT,               -- 消息正文
    message_type TEXT,          -- 目前恒为 text
    datetime TEXT               -- 客户端传入的时间戳字符串
);

CREATE TABLE offline_messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    message_uuid TEXT,          -- 服务端生成的 UUID
    sender_id TEXT,
    receiver_id TEXT,
    content TEXT,
    message_type TEXT,
    datetime TEXT
);
```

> SQLite 标识符大小写不敏感，代码中 `user_Id` 与 `user_id` 混用，二者等价。

## 通信协议

### 帧格式

每个包 = **8 字节定长包头 + Protobuf 包体**，均为大端序：

| 字段 | 长度 | 说明 |
|---|---|---|
| MagicNum | 2 字节 | 固定 `0xABCD` |
| PayloadLen | 4 字节 | 包体字节数，上限 10 MB |
| CRC16 | 2 字节 | 对包体计算，初值 `0xFFFF`、多项式 `0xA001` |
| Body | N 字节 | 序列化后的 `mechat.Packet` |

解包实现（`protocol.cpp::unpackMessage`）：

- 缓冲区不足一帧时保留，等待下次 `readyRead`（处理 TCP 粘包 / 半包）
- Magic 不匹配：丢弃 1 字节后重新同步
- PayloadLen 超过上限：丢弃 1 字节后重新同步
- CRC 校验失败：丢弃整帧
- 解析成功后再用 `Packet.ParseFromArray` 校验，`type` 不在 `(UNKNOWN, OFFLINE_MESSAGE]` 范围内则告警丢弃

### 包体定义

```proto
message Packet {
  MessageType type = 1;
  oneof payload { ... }   // 与 type 对应的具体消息
}
```

完整定义见 `src/message.proto`，字段编号一旦发布只增不改；**修改后必须同步客户端的 `../meChatClient/src/network/message.proto`**。

### 消息类型与行为

| 值 | 类型 | 方向 | 服务端行为 |
|---|---|---|---|
| 1 | `MESSAGE` | C→S→C | 字段缺失直接丢弃；写入 `messages`；接收方在线则原样转发，离线则写 `offline_messages` |
| 2 / 3 | `LOGIN_REQUEST` / `LOGIN_RESULT` | C→S / S→C | 明文比对 `users.password`；成功建立 socket↔userId 映射、回包并主动推送该用户头像 |
| 4 / 5 | `REGISTER_REQUEST` / `REGISTER_RESULT` | 双向 | 三个字段均不可为空；ID 已存在回 `用户ID已存在`；插入失败回 `操作无效` |
| 6 / 7 | `USER_INFO_REQUEST` / `USER_INFO` | 双向 | 查 `users` 填充昵称/邮箱/注册时间/签名/性别，`user_status` 恒为 `online`；查不到也回空包 |
| 8 / 9 | `FRIEND_LIST_REQUEST` / `FRIEND_LIST` | 双向 | userId 取自 socket 映射（忽略包内字段）；逐好友补昵称/签名/邮箱并推送头像；结束后补发离线消息 |
| 10 / 11 | `HEARTBEAT` / `HEARTBEAT_RESPONSE` | 双向 | 只回包，不做超时检测与踢人 |
| 12 / 13 | `SEARCH_FRIEND` / `SEARCH_FRIEND_LIST` | 双向 | 按 ID/昵称 `LIKE` 模糊匹配，排除自己与已有好友；`result=false` 表示数据库异常 |
| 14 / 15 | `ADD_FRIEND` / `ADD_FRIEND_RESULT` | 双向 | 目标不存在回 `添加失败`；插入 `friendships`（备注=对方昵称）；成功后推送对方头像 |
| 16 / 17 | `DELETE_FRIEND` / `DELETE_FRIEND_RESULT` | 双向 | 只删发起方这条单向关系；SQL 执行成功即 `result=true`（即使没删到行） |
| 18 | `USER_STATUS` | C→S / S→C | userId 取自 socket 映射；转发给其他在线用户。未登录即发送会被直接断连 |
| 19 / 20 | `AVATAR_REQUEST` / `AVATAR_DATA` | 双向 | 请求时按硬编码路径读文件回 `AVATAR_DATA`（`bytes` 字段，非 Base64）；上传时写入 `./images/avatar/` |
| 21 | `OFFLINE_MESSAGE` | S→C | 拉取好友列表后逐条下发，每条包含一个 `ChatMessage`，发送后立即从表里删除 |

未实现：退出登录（协议中也没有对应消息类型），客户端断开连接即视为离线；文件传输、朋友圈等均为客户端界面占位。

### 头像格式

`AvatarData.avatar_data` 是 `bytes`，直接承载 PNG 原始字节，非 Base64。客户端落盘为 `{userId}.png`。

## 已知限制

- **密码明文**：直接与数据库明文比对，生产环境需改加盐哈希。
- **性别字段类型不匹配**：库中 `sex` 为 TEXT，`handleUserInfoRequest` 却按 `toInt()` 读取，非数字值会返回 0。
- **明文 TCP**：无 TLS，公网部署需自行加通道加密。
- **头像路径不一致**：上传写 `./images/avatar/`，下发读 `/home/voyager/build/images/avatar/`，部署前必须统一。
- **目录不自动创建**：头像目录或数据库目录缺失会导致静默失败（仅打印日志）。
- **单线程同步 IO**：所有连接在同一事件循环中处理，SQLite 查询同步执行，不适合高并发场景。
- **好友关系单向**：A 加 B 后 B 的好友列表中没有 A；删除同理。
- **离线消息无 ACK**：补发后立即删除，客户端中途断开会丢消息。
- **无心跳超时**：只响应心跳，不主动检测掉线。
- **在线状态未上报**：客户端目前不发送 `USER_STATUS`，实际以登录 / 断连为准。

## 日志输出

运行时通过 Qt 日志输出：新连接与断开、登录/注册结果、消息收发与落库、离线消息补发、好友操作、头像读写、SQL 错误等。

## 许可证

本项目仅供学习和参考使用。
