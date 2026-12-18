#!/bin/bash
# 冒烟测试：检查已安装的 rime-ice-for-ubuntu 在一个“新用户”身上是否正常。
# 在隔离的 D-Bus 会话里另起一个 fcitx5（临时的配置和数据目录，没有 ~/.config/fcitx5/profile，
# 所以用的是包里的 /etc/xdg/fcitx5/profile），不碰正在运行的 fcitx5 和你自己的配置。
#
# 用法: tests/smoke.sh
# 需要: 已安装 dist/install.deb，以及 sudo scripts/install-test-deps.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)

if [ "${1:-}" = --inside ]; then
    # 在隔离的 D-Bus 会话里：假托盘宿主 → fcitx5 → 检查
    python3 -I "$HERE/fakewatcher.py" "$T/sni" & watcher=$!
    sleep 0.5
    fcitx5 >"$T/fcitx5.log" 2>&1 & fcitx=$!
    status=0
    timeout 900 python3 -I "$HERE/smoke.py" "$T/sni" || status=$?
    kill "$fcitx" "$watcher" 2>/dev/null || true
    wait 2>/dev/null || true
    if [ "$status" != 0 ]; then
        echo "---- fcitx5 日志（最后 40 行）----"
        tail -n 40 "$T/fcitx5.log"
    fi
    exit "$status"
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/config" "$T/data" "$T/runtime"
chmod 700 "$T/runtime"
env -u DISPLAY -u WAYLAND_DISPLAY -u DBUS_SESSION_BUS_ADDRESS \
    T="$T" XDG_RUNTIME_DIR="$T/runtime" XDG_CONFIG_HOME="$T/config" XDG_DATA_HOME="$T/data" \
    XDG_CONFIG_DIRS=/etc/xdg \
    dbus-run-session -- "$0" --inside
