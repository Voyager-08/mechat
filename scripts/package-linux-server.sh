#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 3 ]]; then
    printf 'Usage: %s <build-dir> <destination> <Qt5-qsqlite.so>\n' "$0" >&2
    exit 2
fi
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
build="$1"
destination="$2"
plugin="$3"
mkdir -p "$destination"/{bin,lib,plugins/sqldrivers,sql/sqlite}
cmake --install "$build" --prefix "$(cd -- "$destination" && pwd)" --component mechat-server
cp "$plugin" "$destination/plugins/sqldrivers/libqsqlite.so"
cp "$repo/meChatServer/schema.sql" "$repo/meChatServer/README.md" "$destination/"

for artifact in "$build/bin/meChatServer" "$plugin"; do
    dependencies="$(ldd "$artifact")"
    if [[ "$dependencies" == *'not found'* ]]; then
        printf 'Missing runtime dependencies for %s\n%s\n' "$artifact" "$dependencies" >&2
        exit 1
    fi
    while read -r soname path; do
        # The dynamic loader and glibc must come from the destination distribution.
        case "$soname" in
            ld-linux*|libc.so.*|libm.so.*|libdl.so.*|libpthread.so.*|librt.so.*|libresolv.so.*|libutil.so.*|libanl.so.*|libnss_*) continue ;;
        esac
        bundled="$destination/lib/$soname"
        if [[ -f "$bundled" ]] && ! cmp -s "$path" "$bundled"; then
            printf 'Incompatible copies of %s in the runtime dependency set\n' "$soname" >&2
            exit 1
        fi
        cp -L "$path" "$bundled"
    done < <(awk '$2 == "=>" && $3 ~ /^\// { print $1, $3 }' <<< "$dependencies")
done

cat > "$destination/bin/qt.conf" <<'CONF'
[Paths]
Prefix=..
Plugins=plugins
CONF
cat > "$destination/run.sh" <<'RUN'
#!/usr/bin/env bash
set -euo pipefail
package="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export LD_LIBRARY_PATH="$package/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
cd "$package/bin"
exec ./meChatServer "$@"
RUN
chmod +x "$destination/run.sh"
