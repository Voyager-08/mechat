# AGENTS.md

本仓库通过根目录 CMake 按需构建 Qt 6 客户端和 Qt 5 服务端。客户端采用 C++17，源码位于本目录，公共 Protobuf 协议位于 `../common/protocol/`。

## 1. 客户端目录与职责

- `src/main.cpp` 创建 EventBus、NetworkManager 和 DatabaseManager。
- `src/core/` 管理登录、主窗口、聊天窗口和消息气泡。
- `src/network/` 处理 QTcpSocket 与 PacketCodec。帧使用 8 字节头部，含 Magic、长度和 CRC16。
- `src/sql/` 负责 SQLite 持久化，`src/modelView/` 管理列表和消息渲染。
- `CMakeLists.txt` 维护客户端源文件清单，`resources.qrc` 登记资源。

## 2. 环境准备（Windows）

安装 Qt 6.12.1 MSVC x64 SDK、Visual Studio 2022 v143 x64 工具集、Windows SDK、CMake 3.24+、Ninja 和 Git。用 `Qt6_ROOT` 或本机 CMakeUserPresets 指定 SDK，并从 Visual Studio 2022 x64 开发环境配置。使用根目录 `scripts/bootstrap.ps1` 检查。vcpkg Manifest 负责 Protobuf。完整说明见[根目录 README](../README.md#快速开始)。

## 3. 构建、运行与验证

从仓库根目录使用 `windows-client-debug` 或 `windows-client-release`：

```powershell
cmake --preset windows-client-debug
cmake --build --preset windows-client-debug
ctest --preset windows-client-debug
```

在 `build/msvc2022/windows-client-debug/bin/` 启动 `meChatClient.exe`。客户端头像、SQLite 数据和登录历史相对于工作目录。修改客户端后应检查启动登录窗口并联调收发消息。Trae / VS Code 打开客户端目录时可沿用 `scripts/build.ps1` 任务。

## 4. 必须遵守的架构约束

1. **UI 不直接调用服务层**。UI 只 `emit` EventBus 的 `send*` 请求信号，服务层结果只经 `publish*` 响应信号回到 UI。新增交互时同步扩 `eventbus.h/.cpp` 的绑定函数，而不是在窗口里 new 一个 NetworkManager。
2. **网络层与数据库层运行在子线程**（`main.cpp` 中 `moveToThread`），跨线程一律走信号槽 / `QMetaObject::invokeMethod`，不要在 UI 线程做阻塞 IO 或长事务。
3. **动态创建的窗口用 `QPointer`** 防御悬空指针。
4. **列表与消息渲染走 Model + Delegate**，不要往界面塞 QWidget 刷数据。
5. **服务端地址只通过环境变量配置**：`MECHAT_SERVER_HOST`（默认 `127.0.0.1`）、`MECHAT_SERVER_PORT`（默认 `6452`）。注意把变量设成空字符串会覆盖默认值，导致连不上。

## 5. 协议改动流程

1. 修改 `../common/protocol/message.proto`，已发布字段编号只增不改。
2. 在 `src/network/packetcodec.cpp` 或 `networkmanager.cpp` 的分发处维护对应消息类型。
3. 重新构建并运行协议测试。生成的 `message.pb.h` 位于构建目录。

## 6. 增删文件时的固定动作

- [`CMakeLists.txt`](CMakeLists.txt) 的 `add_executable` 是**手写源文件清单**，新增 `.cpp/.h/.ui` 必须手动加进去，否则报「找不到符号」。
- 新增 `.ui` 由 AUTOUIC 生成 `ui_xxx.h`；带 `Q_OBJECT` 的类由 AUTOMOC 处理，无需手工跑 moc/uic。
- 新增图片资源要同时登记到 [`resources.qrc`](resources.qrc)。
- 源文件统一 UTF-8；不要引入除 Qt / Protobuf 之外的新第三方依赖。

## 7. 代码与提交风格

- C++17，Qt 命名习惯；注释使用中文，与现有文件保持一致。
- 提交信息为 `type: 中文描述`，例如 `fix: 修复头像路径写入失败`、`docs: 完善仓库 README`。
- 不要提交 `build/`、`*.exe`、`*.dll` 等产物（已在 `.gitignore` 中忽略）。

## 8. 已知坑

- **`CMakeLists.txt` 的文件名大小写**：曾误写成 `CmakeLists.txt`，已改名，不要再改回去。
- **首次构建前** `ui_chatwindow.h`、`message.pb.h` 不存在，IDE 报错属预期，构建一次即消失。
- **密码明文存储、明文 TCP、离线消息无 ACK、退出登录未实现**是已知限制，不是待复现的 bug。
