#!/bin/bash
# 把雾凇拼音（固定提交）+ librime 1.7.3 兼容补丁 + 托盘图标
# + 改过显示的 fcitx5-rime 插件（fcitx5-rime/）+ 修过的 fcitx5 托盘模块（fcitx5/）打成一个 deb。
#
# 用法: ./build.sh                 产物在 dist/：deb、SHA256SUMS、指向 deb 的 install.deb
#       ./build.sh --print-version  只输出 deb 版本号
#       ./build.sh --print-tag      只输出对应的发布标签（git tag）
# 编译依赖: sudo scripts/install-build-deps.sh（只需在打包的机器上装一次）
set -euo pipefail

# ---- 版本设置：升级雾凇或改了打包内容时只改这里 ----
RIME_ICE_REPO=https://github.com/iDvel/rime-ice.git
RIME_ICE_SHA=a324536f15d62f0f46315c4ee93f58d01d294342   # 已审查的雾凇提交
REVISION=10                           # 本项目的打包修订号；同一个雾凇提交每次发布 +1，换雾凇提交时回到 1
FCITX5_RIME_VERSION=5.0.11-1          # 插件只和这个版本的 fcitx5-rime 配套（Ubuntu 22.04）
FCITX5_VERSION=5.0.14-1               # 托盘模块只和这个版本的 fcitx5-modules 配套
# ---------------------------------------------------------

HERE=$(cd "$(dirname "$0")" && pwd)
PKG=rime-ice-for-ubuntu
SRC=$HERE/src
OUTDIR=${OUTDIR:-$HERE/dist}
COMMIT=${RIME_ICE_SHA:0:7}

# 雾凇源码：src/ 里没有这个提交就只取这一个提交（不带历史）
if ! git -C "$SRC" cat-file -e "$RIME_ICE_SHA^{commit}" 2>/dev/null; then
    echo "获取雾凇 $COMMIT ..." >&2
    [ -d "$SRC/.git" ] || git init -q "$SRC"
    for try in 1 2 3; do   # 网络偶尔断，重试几次
        git -C "$SRC" fetch -q --depth 1 "$RIME_ICE_REPO" "$RIME_ICE_SHA" && break
        [ "$try" = 3 ] && { echo "获取雾凇失败" >&2; exit 1; }
        sleep $((try * 10))
    done
fi

COMMIT_DATE=$(git -C "$SRC" log -1 --format=%cd --date=format:%Y.%m.%d "$RIME_ICE_SHA")
VERSION="${COMMIT_DATE}+git.${COMMIT}-${REVISION}"
case "${1:-}" in
    --print-version) echo "$VERSION"; exit 0 ;;
    --print-tag) echo "v${COMMIT_DATE}-${COMMIT}-${REVISION}"; exit 0 ;;
    "") ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
esac

ARCH=$(dpkg --print-architecture)
MULTIARCH=$(dpkg-architecture -qDEB_HOST_MULTIARCH)
mkdir -p "$OUTDIR"
OUT=$OUTDIR/${PKG}_${VERSION}_${ARCH}.deb

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/rime-ice-for-ubuntu.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
DATA=$STAGE/usr/share/rime-data
DOC=$STAGE/usr/share/doc/$PKG
ICONS=$STAGE/usr/share/icons/hicolor
mkdir -p "$DATA" "$DOC" "$ICONS" "$STAGE/DEBIAN"

# 1. 雾凇文件 -> /usr/share/rime-data（不要其他平台和仓库维护用的文件）
git -C "$SRC" archive "$RIME_ICE_SHA" | tar -x -C "$DATA" \
    --exclude=others --exclude=.github --exclude=.gitignore --exclude=AGENTS.md \
    --exclude=README.md --exclude=LICENSE --exclude='recipe.*' \
    --exclude=squirrel.yaml --exclude=weasel.yaml
git -C "$SRC" show "$RIME_ICE_SHA:LICENSE" > "$DOC/copyright"
git -C "$SRC" show "$RIME_ICE_SHA:README.md" > "$DOC/README.md"

# 2. 兼容补丁
python3 -I "$HERE/apply-compat.py" "$DATA"

# 2b. Ctrl+Space 在 Rime 内切换中/英（配合 3c 的 fcitx5 默认输入法列表）
python3 -I "$HERE/apply-local.py" "$DATA"

# 3. 托盘图标（方案 B）
python3 -I "$HERE/mkicons.py" b "$ICONS" svg >/dev/null

# 3a. fcitx5-rime 插件：切换提示和托盘菜单显示“中/繁/英”，见 fcitx5-rime/rime-ice-for-ubuntu.patch；
#     rime.conf 只改了图标（菜单里用 symbolic 图标）
mkdir -p "$STAGE/usr/lib/$MULTIARCH/fcitx5" "$STAGE/usr/share/fcitx5/inputmethod"
"$HERE/fcitx5-rime/build.sh" "$STAGE/usr/lib/$MULTIARCH/fcitx5/rime.so" \
    "$STAGE/usr/share/fcitx5/inputmethod/rime.conf" "$DOC/fcitx5-rime.copyright"

# 3a2. fcitx5 托盘模块：每次启动用不同的托盘名字，重启后 GNOME 不会留下旧图标，见 fcitx5/notificationitem.patch
"$HERE/fcitx5/build.sh" "$STAGE/usr/lib/$MULTIARCH/fcitx5/libnotificationitem.so" "$DOC/fcitx5.copyright"

# 3b. 开机自启 + 输入法环境变量（干净机器上 fcitx5 包本身不提供这两样）
#     用户自己的 ~/.config/autostart/org.fcitx.Fcitx5.desktop 同名，会覆盖这个，不会启动两次。
GENERATOR=$STAGE/usr/lib/systemd/user-environment-generators/90-rime-ice-for-ubuntu
mkdir -p "$STAGE/etc/xdg/autostart" "$(dirname "$GENERATOR")" \
         "$STAGE/etc/X11/Xsession.d" "$STAGE/etc/profile.d"
cat > "$STAGE/etc/xdg/autostart/org.fcitx.Fcitx5.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Fcitx 5
Exec=/usr/bin/fcitx5
Icon=fcitx
NoDisplay=true
X-GNOME-Autostart-Phase=Applications
X-GNOME-AutoRestart=false
X-GNOME-Autostart-Notify=false
X-KDE-autostart-after=panel
EOF
# systemd --user 在 30-systemd-environment-d-generator 之后调用，登录脚本也用它判断。
cat > "$GENERATOR" <<'EOF'
#!/bin/sh
# 只认 im-config 生成的简单配置，遇到其他命令或混合配置就交给 im-config。
if [ ! -r "${HOME:-/nonexistent}/.xinputrc" ] &&
   [ -z "${XMODIFIERS:-}" ] && [ -z "${GTK_IM_MODULE:-}" ] &&
   [ -z "${QT_IM_MODULE:-}" ] && [ -z "${CLUTTER_IM_MODULE:-}" ] &&
   { [ ! -e /etc/X11/xinit/xinputrc ] ||
     [ "$(awk '
         /^[[:space:]]*(#|$)/ { next }
         $1 == "run_im" && ($2 == "default" || $2 == "fcitx5") && (NF == 2 || $3 ~ /^#/) { ok = 1; next }
         { other = 1 }
         END { if (ok && !other) print "yes" }
     ' /etc/X11/xinit/xinputrc 2>/dev/null)" = yes ]; }; then
    printf '%s\n' GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx \
        CLUTTER_IM_MODULE=fcitx SDL_IM_MODULE=fcitx
fi
exit 0
EOF
chmod 755 "$GENERATOR"

# apt remove 后只剩两个登录脚本。只在子 shell 中导出已有值，让 generator 也能看到未导出的变量。
XSESSION=$STAGE/etc/X11/Xsession.d/65rime-ice-for-ubuntu
cat > "$XSESSION" <<'EOF'
if [ -x /usr/lib/systemd/user-environment-generators/90-rime-ice-for-ubuntu ] &&
   [ -n "$(
       export HOME XMODIFIERS GTK_IM_MODULE QT_IM_MODULE CLUTTER_IM_MODULE
       /usr/lib/systemd/user-environment-generators/90-rime-ice-for-ubuntu
   )" ]; then
    export GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx
    export CLUTTER_IM_MODULE=fcitx SDL_IM_MODULE=fcitx
fi
EOF
{
    echo 'if [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then'
    sed 's/^/    /' "$XSESSION"
    echo 'fi'
} > "$STAGE/etc/profile.d/65-rime-ice-for-ubuntu.sh"

# 3c. fcitx5 默认输入法列表：只有 Rime，没有“键盘 - 英语”，
#     这样 fcitx5 不拦截 Ctrl+Space / 左 Shift，中英切换都在 Rime 里，托盘显示“中”/“英”。
#     只对还没有 ~/.config/fcitx5/profile 的用户生效；用户自己的配置优先。
mkdir -p "$STAGE/etc/xdg/fcitx5"
cat > "$STAGE/etc/xdg/fcitx5/profile" <<'EOF'
[Groups/0]
Name=默认
Default Layout=us
DefaultIM=rime

[Groups/0/Items/0]
Name=rime
Layout=

[GroupOrder]
0=默认
EOF
# 自动启动项和默认 profile 若留在 /etc/xdg，卸载后仍会启动 fcitx5、选中 Rime。
printf '%s\n' \
    /etc/X11/Xsession.d/65rime-ice-for-ubuntu \
    /etc/profile.d/65-rime-ice-for-ubuntu.sh > "$STAGE/DEBIAN/conffiles"

# 4. 和其他包同名的文件用 dpkg-divert 让开：
#    default.yaml 属于 rime-prelude；rime.so、rime.conf、48x48 和 scalable 图标属于 fcitx5-rime；
#    libnotificationitem.so 属于 fcitx5-modules。
#    用固定规则而不是查本机 dpkg，这样在哪台机器上打包结果都一样。
DIVERTS=(/usr/share/rime-data/default.yaml "/usr/lib/$MULTIARCH/fcitx5/rime.so"
         /usr/share/fcitx5/inputmethod/rime.conf "/usr/lib/$MULTIARCH/fcitx5/libnotificationitem.so")
for n in fcitx-rime fcitx-rime-im fcitx-rime-latin fcitx-rime-disable; do
    for p in "" org.fcitx.Fcitx5.; do
        DIVERTS+=("/usr/share/icons/hicolor/48x48/apps/$p$n.png"
                  "/usr/share/icons/hicolor/scalable/apps/$p$n.svg")
    done
done
for f in "${DIVERTS[@]}"; do [ -f "$STAGE$f" ] || { echo "缺少 $f" >&2; exit 1; }; done
echo "需要 divert 的文件: ${#DIVERTS[@]} 个"

cat > "$STAGE/DEBIAN/preinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = install ] || [ "\$1" = upgrade ]; then
    for f in ${DIVERTS[*]}; do
        dpkg-divert --package $PKG --add --rename --divert "\$f.rime-ice-orig" "\$f" >/dev/null
    done
fi
EOF

cat > "$STAGE/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e
case "\$1" in
    remove|purge|abort-install|disappear)
        for f in ${DIVERTS[*]}; do
            dpkg-divert --package $PKG --remove --rename --divert "\$f.rime-ice-orig" "\$f" >/dev/null
        done
        ;;
esac
EOF

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = configure ]; then
    echo "rime-ice-for-ubuntu: 雾凇拼音已装到 /usr/share/rime-data。"
    echo "  已配置过输入法或应用无法输入中文时，请以当前用户执行 im-config -n fcitx5，然后注销并重新登录。"
    echo "  首次安装请注销并重新登录。未配置 im-config、系统使用默认或 fcitx5 且未设置输入法变量时，"
    echo "  systemd 用户服务与 X11 / Wayland 登录脚本通过同一个生成器设置 fcitx 环境变量。"
    echo "  卸载时生成器会被移除，保留的登录脚本随即失效。"
    echo "  在托盘菜单里对 Rime 选“重新部署”即可生效（首次约 20 秒）。"
    echo "  若 ~/.local/share/fcitx5/rime 里还有旧的雾凇副本，它会优先于系统版本。"
    echo "  已替换 fcitx5-rime 插件：已登录的话请在托盘菜单选“重新启动”fcitx5。"
    echo "  中/英切换：Ctrl+Space 或左 Shift。以前配置过 fcitx5 的用户，请在 fcitx5 设置里"
    echo "  删掉“键盘 - 英语(美国)”只留 Rime，否则 Ctrl+Space 仍会切到键盘布局。"
    echo "  若与 GNOME 的旧 IBus 输入源冲突，请在“设置 → 键盘 → 输入源”中移除该输入源。"
fi
EOF
chmod 755 "$STAGE/DEBIAN/preinst" "$STAGE/DEBIAN/postrm" "$STAGE/DEBIAN/postinst"

# 5. control 和 md5sums
SIZE_KB=$(du -sk --exclude=DEBIAN "$STAGE" | cut -f1)
cat > "$STAGE/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Architecture: $ARCH
Maintainer: Local Build <root@localhost>
Installed-Size: $SIZE_KB
Depends: fcitx5, fcitx5-modules (= $FCITX5_VERSION), fcitx5-rime (= $FCITX5_RIME_VERSION), librime-plugin-lua, fcitx5-frontend-gtk3, fcitx5-frontend-gtk4, fcitx5-frontend-qt5
Recommends: fcitx5-config-qt
Conflicts: fcitx5-pinyin, fcitx5-chinese-addons, rime-ice-local
Replaces: rime-ice-local
Section: utils
Priority: optional
Homepage: https://github.com/iDvel/rime-ice
Description: 雾凇拼音 (rime-ice $COMMIT) for Ubuntu 22.04 librime 1.7.3
 将雾凇拼音装到 Rime 共享数据目录，并附带：
  - 旧版 librime-lua 兼容补丁（@* 语法、rime.lua、农历数据库路径）
  - 白色描边“中/英”托盘图标
  - Ctrl+Space / 左 Shift 在 Rime 内切换中/英（fcitx5 默认只启用 Rime）
  - 改过显示的 fcitx5-rime $FCITX5_RIME_VERSION 插件：切换提示和托盘显示“中/繁/英”，
    托盘菜单显示“中文 · 方案名”、选项子菜单（繁体输出等），“同步”改名“备份词库”，
    菜单图标跟随菜单文字颜色（symbolic）
  - 修过的 fcitx5 $FCITX5_VERSION 托盘模块：重启 fcitx5 后不会多出旧的托盘图标
 安装时会移除 fcitx5 自带拼音（含云拼音）。
EOF

chmod -R u=rwX,go=rX "$STAGE"
chmod 755 "$STAGE/DEBIAN"/{preinst,postrm,postinst}
(cd "$STAGE" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | xargs -0 md5sum > DEBIAN/md5sums)

dpkg-deb --root-owner-group -Zxz --build "$STAGE" "$OUT" >/dev/null
ln -sf "$(basename "$OUT")" "$OUTDIR/install.deb"
(cd "$OUTDIR" && sha256sum "$(basename "$OUT")" > SHA256SUMS)
echo "完成: $OUT"
ls -lh "$OUT"
