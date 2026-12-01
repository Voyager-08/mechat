# AGENTS.md

本仓库包含两个**相互独立**的项目，构建环境完全不同：

| 项目 | 技术栈 | 平台 | 本文档 |
|---|---|---|---|
| `meChatClient` | C++17 · Qt 6（Core/Widgets/Sql/Network）· QWidget · Model/View · Protobuf | Windows | ✅ 覆盖 |
| `meChatServer` | C++17 · Qt 5（Core/Network/Sql）· QTcpServer · Protobuf | Linux | ❌ 不覆盖 |

**本文件只负责保证 `meChatClient` 能构建、能运行。** 服务端有自己的 `CMakeLists.txt` 与 `make.sh`，在 Linux 上单独构建，不要用客户端的工具链去配置它。

面向在本仓库中工作的 AI 编码代理（以及新加入的开发者）：在不破坏现有架构与协议的前提下，独立完成「改代码 → 构建 → 运行 → 验证」闭环。

## 1. 客户端目录与职责

```
meChatClient/
  CMakeLists.txt         唯一构建入口（源文件为手写清单，见第 6 节）
  resources.qrc          Qt 资源清单
  .vscode/               编辑器配置（任务 / 调试 / IntelliSense，打开本目录时生效）
  scripts/build.ps1      环境检测 / 构建 / 部署 / 运行脚本
  AGENTS.md              本文件
  src/main.cpp           Composition Root：创建 EventBus / NetworkManager / DatabaseManager
  src/core/              登录、主窗口、聊天窗口、消息气泡（UI 层，只发信号不直接调服务）
  src/event/eventbus.*   纯信号中介（UI ↔ 服务层的唯一通道）
  src/network/           QTcpSocket 通信、PacketCodec 编解码、message.proto
  src/sql/               本地 SQLite 持久化（连接、DAO）
  src/modelView/         Model + Delegate（所有列表/消息渲染）
  src/custom/            自定义控件与数据结构 struct.h（MessageInfo / UserInfo / FriendInfo）
  images/ Data/ sqlite/  运行期数据目录，均相对**工作目录**读取
```

协议包体为 Protobuf `Packet`，帧格式为 8 字节包头（Magic `0xABCD` + 长度 + CRC16/Modbus）+ 包体；编解码在 `src/network/packetcodec.*`。

> `.vscode` 只对「打开的那个文件夹」生效，因此请用 Trae 打开 **`meChatClient` 目录**进行开发；服务端目录单独打开、单独构建。

## 2. 环境准备（Windows）

依赖：Qt 6、Protobuf（`protoc` + C++ runtime）、CMake、MinGW（或 MSVC）、Ninja。

依赖通过环境变量定位，**不要往 CMakeLists 里写死盘符**：

| 变量 | 含义 |
|---|---|
| `QTDIR` | Qt 套件目录，例如 `C:\Qt\6.12.1\mingw_64` |
| `PROTOBUF_ROOT` | Protobuf 安装目录（含 `include\google\protobuf` 与 `lib`） |
| `VCPKG_ROOT` | 可选，存在时 CMake 自动启用 vcpkg 工具链 |
| `MECHAT_GDB` | gdb 路径，仅调试需要 |

探测并写入用户环境变量（之后重启 IDE 生效）：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Setup
```

只查看探测结果、不改动任何东西：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -ListEnv
```

## 3. 构建 / 运行 / 验证

统一入口：[`scripts/build.ps1`](scripts/build.ps1)，负责定位工具链、CMake 配置、编译、`windeployqt` 部署、运行。

```powershell
# Release 构建（含 windeployqt：Qt DLL + sqldrivers\qsqlite.dll）
powershell -ExecutionPolicy Bypass -File scripts/build.ps1

# Debug 构建并直接运行
powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Config Debug -Run

# 清理后重建
powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Clean

# 等价的手工命令（脚本内部就是这两步）
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release `
      -DCMAKE_PREFIX_PATH="$env:QTDIR;$env:PROTOBUF_ROOT"
cmake --build build
```

- 产物：`build/bin/meChatClient.exe`；`compile_commands.json` 在 `build/`。
- IDE（Trae / VS Code，打开**`meChatClient` 目录**）：`Ctrl+Shift+B` 走默认任务 `构建: 客户端 (Release)`；任务 `运行: 客户端` 直接启动；F5 用 `调试客户端 (Debug + gdb)`。
- 工作目录必须是本目录（或已部署且补齐数据目录的 `build/bin`），否则头像、登录历史、SQLite 会写到错误位置。

验证标准：编译零错误 → 能启动到登录界面 → 登录/收发消息不崩溃 → 控制台除预期的 `Connection refused`（服务端未启动）外无新增异常输出。仓库没有单元测试，靠运行验证。

## 4. 必须遵守的架构约束

1. **UI 不直接调用服务层**。UI 只 `emit` EventBus 的 `send*` 请求信号，服务层结果只经 `publish*` 响应信号回到 UI。新增交互时同步扩 `eventbus.h/.cpp` 的绑定函数，而不是在窗口里 new 一个 NetworkManager。
2. **网络层与数据库层运行在子线程**（`main.cpp` 中 `moveToThread`），跨线程一律走信号槽 / `QMetaObject::invokeMethod`，不要在 UI 线程做阻塞 IO 或长事务。
3. **动态创建的窗口用 `QPointer`** 防御悬空指针。
4. **列表与消息渲染走 Model + Delegate**，不要往界面塞 QWidget 刷数据。
5. **服务端地址只通过环境变量配置**：`MECHAT_SERVER_HOST`（默认 `127.0.0.1`）、`MECHAT_SERVER_PORT`（默认 `6452`）。注意把变量设成空字符串会覆盖默认值，导致连不上。

## 5. 协议改动流程

1. 修改 `src/network/message.proto`，字段编号一旦发布**只增不改**。
2. 服务端的 `meChatServer/src/message.proto` 需要人工同步（两个项目不共享代码）；不同步只影响联调，不影响客户端单独编译运行。
3. 在 `src/network/packetcodec.cpp` / `networkmanager.cpp` 的分发处补齐消息类型分支。
4. 重新构建；`message.pb.h` 是构建产物，首次构建前 IDE 对它的 include 报错属正常现象。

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

- **Protobuf 未安装时 CMake 会直接失败**并打印中文安装提示，这是预期行为，不是脚本缺陷。
- **`CMakeLists.txt` 的文件名大小写**：曾误写成 `CmakeLists.txt`，已改名，不要再改回去。
- **首次构建前** `ui_chatwindow.h`、`message.pb.h` 不存在，IDE 报错属预期，构建一次即消失。
- **MinGW 的 `cc1plus.exe` 依赖 `C:\Qt\Tools\mingwXXXX_64\bin` 在 PATH 中**，否则会出现「编译器无法编译测试程序」且无报错信息；`scripts/build.ps1` 已自动处理，手工执行 cmake 时需自己注意。
- **密码明文存储、明文 TCP、离线消息无 ACK、退出登录未实现**是已知限制，不是待复现的 bug。
