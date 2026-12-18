#!/bin/bash
# 编译打过 rime-ice-for-ubuntu 补丁的 fcitx5-rime 5.0.11，产出 rime.so 和输入法配置 rime.conf。
# 用法: fcitx5-rime/build.sh <输出的 rime.so 路径> <输出的 rime.conf 路径> [许可证说明的输出路径]
# 需要的编译依赖见 scripts/install-build-deps.sh
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$1
CONF_OUT=$2
LICENSE_OUT=${3:-}
TARBALL=$HERE/fcitx5-rime-5.0.11.tar.xz
SHA256=f00fd7d53bf22d7f14c66946dbd84f70d22334ad72198e2213e8f13447168cb4   # download.fcitx-im.org 官方发布包，与 Ubuntu 22.04 源码包内容一致

echo "$SHA256  $TARBALL" | sha256sum -c --quiet
for p in libfcitx5core-dev fcitx5-modules-dev librime-dev extra-cmake-modules; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'ok installed' || {
        echo "缺少编译依赖 $p，请先运行: sudo scripts/install-build-deps.sh" >&2
        exit 1
    }
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
tar -xf "$TARBALL" -C "$WORK"
SRC=$WORK/fcitx5-rime-5.0.11
patch -d "$SRC" -p1 --quiet < "$HERE/rime-ice-for-ubuntu.patch"

# 和 Ubuntu 打包时一样的编译选项（dh + hardening=+all）
eval "$(DEB_BUILD_MAINT_OPTIONS=hardening=+all dpkg-buildflags --export=sh)"
cmake -S "$SRC" -B "$WORK/build" -DCMAKE_BUILD_TYPE=None -DCMAKE_INSTALL_PREFIX=/usr -DRIME_DATA_DIR=/usr/share/rime-data \
      -DCMAKE_INSTALL_LIBDIR="lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)" >/dev/null
# 全部编译：rime.conf（输入法配置，带各语言名字）也是编译时生成的
cmake --build "$WORK/build" -j"$(nproc)" >/dev/null
strip --strip-unneeded -o "$OUT" "$WORK/build/src/rime.so"
install -m 644 "$WORK/build/src/rime.conf" "$CONF_OUT"
if [ -n "$LICENSE_OUT" ]; then
    {
        echo "rime.so 由 fcitx5-rime 5.0.11 修改编译，许可证 LGPL-2.1-or-later。"
        echo "源码：上游发布包 fcitx5-rime-5.0.11.tar.xz 加补丁 rime-ice-for-ubuntu.patch（随本项目分发）。"
        echo
        cat "$SRC/LICENSES/LGPL-2.1-or-later.txt"
    } > "$LICENSE_OUT"
fi
echo "fcitx5-rime 已编译: $OUT"
