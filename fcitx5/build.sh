#!/bin/bash
# 编译打过补丁的 fcitx5 5.0.14 托盘模块，只产出 libnotificationitem.so。
# 用法: fcitx5/build.sh <输出的 libnotificationitem.so 路径> [许可证说明的输出路径]
# 需要的编译依赖见 scripts/install-build-deps.sh
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$1
LICENSE_OUT=${2:-}
TARBALL=$HERE/fcitx5-5.0.14.tar.xz
SHA256=d30658323f6620c43e306af233980b2dbd765ee2240ac7db865c00052d1c313b   # download.fcitx-im.org 官方发布包，与 Ubuntu 22.04 源码包内容一致

echo "$SHA256  $TARBALL" | sha256sum -c --quiet

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
tar -xf "$TARBALL" -C "$WORK"
SRC=$WORK/fcitx5-5.0.14
patch -d "$SRC" -p1 --quiet < "$HERE/notificationitem.patch"

# 源码树的公开头文件必须和系统装的完全一致，否则编出来的模块和系统的 fcitx5 对不上
for pair in Core:fcitx Utils:fcitx-utils Config:fcitx-config; do
    inst=/usr/include/Fcitx5/${pair%%:*}/${pair##*:}
    (cd "$inst" && find . -name '*.h' ! -name '*_export.h') | while read -r h; do
        cmp -s "$inst/$h" "$SRC/src/lib/${pair##*:}/$h" || {
            echo "系统的 fcitx5 头文件和 5.0.14 源码不一致: ${pair##*:}/$h" >&2; exit 1; }
    done
done

# 生成的导出头文件（*_export.h）源码树里没有，从系统装的复制过去，和正常编译时的位置一样
for pair in Core:fcitx/fcitxcore_export.h Utils:fcitx-utils/fcitxutils_export.h Config:fcitx-config/fcitxconfig_export.h; do
    cp "/usr/include/Fcitx5/${pair%%:*}/${pair##*:}" "$SRC/src/lib/${pair##*:}"
done

# config.h：模块用到的只有 HAVE_PIPE2（fcitx-utils/misc_p.h），glibc 有 pipe2
mkdir -p "$WORK/gen"
printf '#define HAVE_PIPE2\n#ifndef _GNU_SOURCE\n#define _GNU_SOURCE\n#endif\n' > "$WORK/gen/config.h"

eval "$(DEB_BUILD_MAINT_OPTIONS=hardening=+all dpkg-buildflags --export=sh)"
cmake -S "$HERE" -B "$WORK/build" -DCMAKE_BUILD_TYPE=None \
      -DFCITX5_SOURCE_DIR="$SRC" -DCONFIG_INCLUDE_DIR="$WORK/gen" >/dev/null
cmake --build "$WORK/build" -j"$(nproc)" >/dev/null
strip --strip-unneeded -o "$OUT" "$WORK/build/libnotificationitem.so"
if [ -n "$LICENSE_OUT" ]; then
    {
        echo "libnotificationitem.so 由 fcitx5 5.0.14 的托盘模块修改编译，许可证 LGPL-2.1-or-later。"
        echo "源码：上游发布包 fcitx5-5.0.14.tar.xz 加补丁 notificationitem.patch（随本项目分发）。"
        echo
        cat "$SRC/LICENSES/LGPL-2.1-or-later.txt"
    } > "$LICENSE_OUT"
fi
echo "fcitx5 托盘模块已编译: $OUT"
