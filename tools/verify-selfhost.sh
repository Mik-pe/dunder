#!/bin/sh
# Rebuild the host compiler, then exercise its public CLI and target runtimes in parallel.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
target=
if [ "${1:-}" = --linux ]; then
    case "${2:-}" in
        arm64) platform=linux/arm64; base=arm64v8/debian ;;
        x86_64) platform=linux/amd64; base=amd64/debian ;;
        *) echo 'usage: tools/verify-selfhost.sh --linux arm64|x86_64 [verification flags]' >&2; exit 2 ;;
    esac
    arch=$2
    target=$arch-linux
    shift 2
    [ "$(uname -s)" = Darwin ] || { echo 'On Linux, run tools/verify-selfhost.sh directly.' >&2; exit 2; }
    kiri=$(command -v kiri) || kiri=/Applications/Kiri.app/Contents/MacOS/kiri
    [ -x "$kiri" ] || { echo 'Install and start Kiri to run Linux tests on macOS.' >&2; exit 1; }
fi

compiler=$(./tools/bootstrap.sh)
temp_parent=${TMPDIR:-/tmp}
if [ -n "$target" ]; then temp_parent=$root/build; fi
work=$(mktemp -d "$temp_parent/dunder-verify.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

if [ -n "$target" ]; then
    "$compiler" run selfhost/embed.ddr -o "$work/embed" -- --check
    "$compiler" skill --check >/dev/null
    mkdir "$work/linux"
    "$compiler" build selfhost/main.ddr --target "$target" -o "$work/linux/$target"
    if [ "$target" != x86_64-linux ]; then
        "$compiler" build selfhost/main.ddr --target x86_64-linux -o "$work/linux/x86_64-linux"
    fi
    "$compiler" build tools/verify.ddr --target "$target" -o "$work/linux/verify"
    "$compiler" build tests/fixtures/verify_selfhost_fixture.ddr --target "$target" -o "$work/linux/verify-selfhost-fixture"
    image=${DUNDER_KIRI_IMAGE:-}
    if [ -z "$image" ]; then
        echo "Preparing Linux $arch test image in Kiri" >&2
        image=$("$kiri" build --platform "$platform" --build-arg "BASE=$base" --load --quiet -t "dunder-linux-test:$arch" - <<'IMAGE'
ARG BASE=debian
FROM ${BASE}:bookworm-slim
ARG TARGETARCH
RUN test "$(dpkg --print-architecture)" = "$TARGETARCH" && \
    apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    binutils-multiarch build-essential ca-certificates clang curl file git gzip \
    libargon2-dev libcurl4-openssl-dev libsqlite3-dev libssl-dev llvm nodejs openssl \
    && rm -rf /var/lib/apt/lists/*
IMAGE
        )
    fi
    set -- sh -ec '
        case "$1:$(uname -m)" in arm64:aarch64|arm64:arm64|x86_64:x86_64) ;;
            *) echo "Kiri guest architecture does not match $1" >&2; exit 1 ;;
        esac
        compiler=/dunder-cross/$1-linux
        shift
        "$compiler" --version
        exec /dunder-cross/verify "$compiler" --cross-verify /dunder-cross "$@"
    ' verify-linux "$arch" "$@"
    argv_probe=0
    if [ "$arch" = x86_64 ]; then
        "$kiri" run --rm --platform "$platform" --entrypoint /bin/bash "$image" \
            -c 'exec -a dunder-argv-probe /bin/sh -c "$1"' probe \
            '[ "$0" = dunder-argv-probe ] || exit 42' || argv_probe=$?
    fi
    case "$argv_probe" in
        0) set -- "$image" "$@" ;;
        42) set -- --cap-drop ALL --cap-add SYS_ADMIN --cap-add SETFCAP --security-opt no-new-privileges \
                --entrypoint /bin/sh "$image" /workspace/tools/kiri-rosetta.sh "$@" ;;
        *) exit "$argv_probe" ;;
    esac
    if [ -f .git ]; then
        common=$(git rev-parse --path-format=absolute --git-common-dir)
        set -- --mount "type=bind,source=$common,target=$common,readonly" "$@"
    fi
    "$kiri" run --rm --platform "$platform" --workdir /workspace \
        --mount "type=bind,source=$root,target=/workspace,readonly" \
        --mount type=volume,target=/workspace/build,volume-nocopy \
        --mount "type=bind,source=$work/linux,target=/dunder-cross,readonly" "$@"
else
    "$compiler" run selfhost/embed.ddr --mir=off -o "$work/embed" -- --check &
    embed_pid=$!
    "$compiler" skill --check >/dev/null &
    skill_pid=$!
    "$compiler" build tools/verify.ddr --mir=off -o "$work/verify" >&2 &
    verify_pid=$!
    embed_rc=0; wait "$embed_pid" || embed_rc=$?
    skill_rc=0; wait "$skill_pid" || skill_rc=$?
    verify_rc=0; wait "$verify_pid" || verify_rc=$?
    [ "$embed_rc" -eq 0 ]
    [ "$skill_rc" -eq 0 ]
    [ "$verify_rc" -eq 0 ]
    "$work/verify" "$compiler" "$@"
fi
