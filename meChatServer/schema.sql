-- meChatServer 数据库初始化脚本
-- 用法：sqlite3 sql/sqlite/mechat.sqlite < schema.sql

CREATE TABLE IF NOT EXISTS users (
    user_Id TEXT PRIMARY KEY,   -- 账号
    user_Nick TEXT,             -- 昵称
    password TEXT,              -- 明文密码（仅学习用途，生产环境需改为加盐哈希）
    email TEXT,
    created_at TEXT,            -- 注册时间，由外部写入，服务端只读
    motto TEXT,                 -- 个性签名
    avatar_path TEXT,           -- 保留字段，服务端按 userId 拼路径，不读此列
    sex TEXT
);

CREATE TABLE IF NOT EXISTS friendships (
    user_Id TEXT,               -- 发起方
    friend_Id TEXT,             -- 好友
    friend_note TEXT,           -- 备注（添加好友时写入的是对方昵称）
    PRIMARY KEY (user_Id, friend_Id)
);

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sender_id TEXT,
    receiver_id TEXT,
    comment TEXT,               -- 消息正文
    message_type TEXT,          -- 目前恒为 text
    datetime TEXT               -- 客户端传入的时间戳
);

CREATE TABLE IF NOT EXISTS offline_messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    message_uuid TEXT,          -- 服务端生成的 UUID
    sender_id TEXT,
    receiver_id TEXT,
    content TEXT,
    message_type TEXT,
    datetime TEXT
);
