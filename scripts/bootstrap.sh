#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
for tool in git cmake ninja g++; do
    if ! command -v "$tool"; then
        printf '%s\n' "Install $tool or add it to PATH before configuring meChat." >&2
        exit 1
    fi
done
cmake --version
ninja --version
g++ --version | sed -n '1p'
if [[ -n "${VCPKG_ROOT:-}" ]]; then
    printf 'vcpkg: %s\n' "$VCPKG_ROOT"
else
    printf 'vcpkg: %s/.deps/vcpkg (initialized on first manifest configure)\n' "$repo"
fi
printf 'Qt 5: %s\n' "${Qt5_ROOT:-${QTDIR:-CMake system search}}"
printf '%s\n' 'Install Qt 5 development files and the QSQLITE driver for the server.'
cd "$repo"
if (( $# )); then
    cmake "$@"
else
    cmake --list-presets
fi
