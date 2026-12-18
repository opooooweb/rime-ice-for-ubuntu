#!/bin/bash
# 安装/卸载检查（需要 root，CI 容器里用；本机请用 scripts/ci-local.sh 在 Docker 里跑）
#   tests/package-check.sh install   安装 dist/install.deb，检查文件完整、dpkg-divert 都在
#   tests/package-check.sh remove    卸载，检查 divert 清干净、原版文件已恢复
set -euo pipefail
cd "$(dirname "$0")/.."
LIB=/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH 2>/dev/null || gcc -print-multiarch)/fcitx5

verify() {  # dpkg --verify 有问题时只打印，这里把输出当作失败
    # 精简系统（如 Docker 的 ubuntu 镜像）按 /etc/dpkg/dpkg.cfg.d 不装文档、手册和翻译，这些“missing”不算
    local out
    out=$(dpkg --verify "$@" 2>&1 | grep -v -E '^missing +/usr/share/(doc|man|locale)/' || true)
    if [ -n "$out" ]; then echo "$out"; echo "✗ dpkg --verify $*"; exit 1; fi
    echo "✓ dpkg --verify $*"
}

case "${1:-}" in
install)
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q ./dist/install.deb
    verify rime-ice-for-ubuntu
    # 应有的数量：包的 preinst 里要让开的文件个数
    want=$(sed -n 's/^    for f in \(.*\); do$/\1/p' /var/lib/dpkg/info/rime-ice-for-ubuntu.preinst | wc -w)
    n=$(dpkg-divert --list | grep -c rime-ice-for-ubuntu || true)
    [ "$want" -gt 0 ] && [ "$n" = "$want" ] || { echo "✗ dpkg-divert 数量 $n（应为 $want）"; exit 1; }
    echo "✓ dpkg-divert $n 个"
    for f in "$LIB/rime.so" "$LIB/libnotificationitem.so" /usr/share/fcitx5/inputmethod/rime.conf; do
        [ -f "$f.rime-ice-orig" ] || { echo "✗ 原版 $(basename "$f") 没有保存"; exit 1; }
    done
    echo "✓ 原版 rime.so、libnotificationitem.so、rime.conf 已保存为 *.rime-ice-orig"
    ;;
remove)
    DEBIAN_FRONTEND=noninteractive apt-get remove -y -q rime-ice-for-ubuntu
    if dpkg-divert --list | grep rime-ice-for-ubuntu; then echo "✗ 卸载后还有 dpkg-divert"; exit 1; fi
    echo "✓ dpkg-divert 已全部移除"
    left=$(find "$LIB" /usr/share/fcitx5 /usr/share/rime-data /usr/share/icons/hicolor -name '*.rime-ice-orig' 2>/dev/null)
    [ -z "$left" ] || { echo "$left"; echo "✗ 还留着 *.rime-ice-orig"; exit 1; }
    verify fcitx5-rime rime-prelude fcitx5-modules
    ;;
*)
    echo "用法: $0 install|remove" >&2; exit 2 ;;
esac
