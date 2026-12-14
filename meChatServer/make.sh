#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
cmake --preset linux-server-release
cmake --build --preset linux-server-release
bin="$repo/build/linux-server-release/bin"
runtime_dir="$bin"
if [[ ! -f "$bin/../sql/sqlite/mechat.sqlite" && -f "$repo/meChatServer/sql/sqlite/mechat.sqlite" ]]; then
    runtime_dir="$repo/meChatServer/build"
    mkdir -p "$runtime_dir"
    printf 'Using existing server data in %s\n' "$repo/meChatServer"
fi
cd "$runtime_dir"
if [[ ! -f ../sql/sqlite/mechat.sqlite ]]; then
    printf '%s\n' 'Initialize build/linux-server-release/sql/sqlite/mechat.sqlite with meChatServer/schema.sql before starting. See README.md.' >&2
    exit 1
fi
exec "$bin/meChatServer"
