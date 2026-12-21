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

XSESSION=/etc/X11/Xsession.d/65rime-ice-for-ubuntu
PROFILE=/etc/profile.d/65-rime-ice-for-ubuntu.sh
GENERATOR=/usr/lib/systemd/user-environment-generators/90-rime-ice-for-ubuntu
AUTOSTART=/etc/xdg/autostart/org.fcitx.Fcitx5.desktop
DEFAULT_PROFILE=/etc/xdg/fcitx5/profile
TEST_HOME=$(mktemp -d)
trap 'rm -rf "$TEST_HOME"' EXIT

check_absent() {
    local file
    for file in "$@"; do
        if [ -e "$file" ] || [ -L "$file" ]; then
            echo "✗ 不应存在 $file"; exit 1
        fi
    done
}

check_hooks() {
    local file
    check_absent /usr/lib/environment.d/90-rime-ice-for-ubuntu.conf \
        /usr/libexec/rime-ice-for-ubuntu/start-fcitx5 \
        /usr/share/glib-2.0/schemas/90_rime-ice-for-ubuntu.gschema.override
    for file in "$XSESSION" "$PROFILE"; do
        [ -f "$file" ] && sh -n "$file" || { echo "✗ $file 缺失或语法错误"; exit 1; }
    done
}

check_generator() {
    local expected=$1
    shift
    if ! env -i PATH="$PATH" HOME="$TEST_HOME" "$@" "$GENERATOR" \
        > "$TEST_HOME/stdout" 2> "$TEST_HOME/stderr" || [ -s "$TEST_HOME/stderr" ]; then
        cat "$TEST_HOME/stderr" >&2
        echo "✗ generator 返回非零或写入 stderr"; exit 1
    fi
    # 按字节比较，空输出也不能含有换行。
    if [ "$expected" = fcitx ]; then
        printf '%s\n' GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx \
            CLUTTER_IM_MODULE=fcitx SDL_IM_MODULE=fcitx > "$TEST_HOME/expected"
    else
        : > "$TEST_HOME/expected"
    fi
    diff -u "$TEST_HOME/expected" "$TEST_HOME/stdout" || {
        echo "✗ generator 预期 $expected，初始变量 $*"; exit 1
    }
}

# 在独立的 sh 中模拟登录。检查子进程实际继承的环境，并确认 source 没有提前退出。
check_session() {
    local session=$1 hook=$2 expected=$3 result
    shift 3
    result=$(env -i PATH="$PATH" HOME="$TEST_HOME" XDG_SESSION_TYPE="$session" "$@" sh -c '
        before=$(env | sort)
        . "$1"
        if [ "$2" = fcitx ]; then
            case "$XDG_SESSION_TYPE" in
                x11) launch=/etc/X11/Xsession.d/70im-config_launch ;;
                wayland) launch=/etc/profile.d/im-config_wayland.sh ;;
            esac
            if [ -r "$launch" ]; then . "$launch"; fi
            actual=$(printenv GTK_IM_MODULE QT_IM_MODULE XMODIFIERS CLUTTER_IM_MODULE SDL_IM_MODULE)
            [ "$actual" = "$(printf "%s\n" fcitx fcitx @im=fcitx fcitx fcitx)" ] || exit 1
        else
            [ "$(env | sort)" = "$before" ] || exit 1
        fi
        [ -z "${IM_CONFIG_PHASE+x}" ] && echo ok
    ' sh "$hook" "$expected") && [ "$result" = ok ] || {
        echo "✗ $session $hook 预期 $expected，初始变量 $*"; exit 1
    }
}

check_inputs() {
    local expected=$1
    shift
    check_generator "$expected" "$@"
    check_session x11 "$XSESSION" "$expected" "$@"
    check_session wayland "$PROFILE" "$expected" "$@"
}

# 仅在测试容器中临时替换系统配置。子 shell 退出时恢复原文件（包括符号链接）。
check_system_config() (
    local cfg=/etc/X11/xinit/xinputrc
    if [ ! -d "${cfg%/*}" ]; then
        mkdir -p "${cfg%/*}"
        trap 'rm -f "$cfg"; rmdir "${cfg%/*}"' EXIT
    elif [ -e "$cfg" ] || [ -L "$cfg" ]; then
        mv "$cfg" "$TEST_HOME/xinputrc.saved"
        trap 'mv -f "$TEST_HOME/xinputrc.saved" "$cfg"' EXIT
    else
        trap 'rm -f "$cfg"' EXIT
    fi
    check_inputs fcitx
    echo 'run_im fcitx5' > "$cfg"
    check_inputs fcitx
    echo 'run_im ibus' > "$cfg"
    check_inputs unchanged
    printf '%s\n' 'run_im default' 'export GTK_IM_MODULE=ibus' > "$cfg"
    check_inputs unchanged
    echo "✓ 系统配置缺失或选择 fcitx5 时兜底，选择 ibus 或含其他命令时三个入口均不介入"
)

check_gtk3() {
    local gtk_dir=${LIB%/*}/gtk-3.0/3.0.0
    local -a display=()
    if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
        display=(xvfb-run -a)
    fi
    if { [ -n "${DISPLAY:-}" ] || [ "${#display[@]}" -gt 0 ]; } &&
       python3 -I -c 'import gi; gi.require_version("Gtk", "3.0")' 2>/dev/null; then
        GTK_IM_MODULE=fcitx "${display[@]}" python3 -I - <<'PY'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk
context = Gtk.IMMulticontext()
context.get_preedit_string()
module = context.get_context_id()
if module != "fcitx":
    raise SystemExit(f"✗ GTK3 解析的输入法模块为 {module!r}")
print("✓ Gtk.IMMulticontext 选中 fcitx")
PY
    else
        # 无图形环境或 GI 绑定时，确认 fcitx 标识确实注册到已安装的 GTK3 插件。
        [ -f "$gtk_dir/immodules/im-fcitx5.so" ] &&
            awk -v module="\"$gtk_dir/immodules/im-fcitx5.so\"" '
                /^"\// { current = $1 }
                $1 == "\"fcitx\"" && current == module { found = 1 }
                END { exit !found }
            ' "$gtk_dir/immodules.cache" || { echo "✗ GTK3 找不到 fcitx 模块"; exit 1; }
        echo "✓ 无可用显示或 GTK3 GI 绑定，已核对 immodules.cache 中 fcitx 对应 im-fcitx5.so"
    fi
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
    check_hooks
    if [ ! -f "$GENERATOR" ] || [ ! -x "$GENERATOR" ] || ! sh -n "$GENERATOR"; then
        echo "✗ $GENERATOR 缺失、不可执行或语法错误"; exit 1
    fi
    grep -Fxq 'Exec=/usr/bin/fcitx5' "$AUTOSTART" || { echo "✗ 自动启动命令错误"; exit 1; }
    check_inputs fcitx
    check_session tty "$PROFILE" unchanged
    check_session "" "$PROFILE" unchanged
    echo "✓ generator 输出五行，X11 / Wayland 导出 fcitx，未设置 IM_CONFIG_PHASE，其他登录 shell 不受影响"

    check_system_config
    for var in XMODIFIERS GTK_IM_MODULE QT_IM_MODULE CLUTTER_IM_MODULE; do
        check_inputs unchanged "$var=existing"
    done
    for choice in ibus none fcitx5; do
        echo "run_im $choice" > "$TEST_HOME/.xinputrc"
        check_inputs unchanged
    done
    echo "✓ 保留已有环境变量及用户 im-config 选择（ibus / none / fcitx5）"
    check_gtk3
    ;;
remove)
    DEBIAN_FRONTEND=noninteractive apt-get remove -y -q rime-ice-for-ubuntu
    if dpkg-divert --list | grep rime-ice-for-ubuntu; then echo "✗ 卸载后还有 dpkg-divert"; exit 1; fi
    echo "✓ dpkg-divert 已全部移除"
    left=$(find "$LIB" /usr/share/fcitx5 /usr/share/rime-data /usr/share/icons/hicolor -name '*.rime-ice-orig' 2>/dev/null)
    [ -z "$left" ] || { echo "$left"; echo "✗ 还留着 *.rime-ice-orig"; exit 1; }
    check_absent "$GENERATOR" "$AUTOSTART" "$DEFAULT_PROFILE"
    check_hooks
    check_session x11 "$XSESSION" unchanged
    check_session wayland "$PROFILE" unchanged
    echo "✓ 自动启动项、默认 profile 和 generator 已移除，保留的登录脚本不改变环境"
    verify fcitx5-rime rime-prelude fcitx5-modules
    ;;
*)
    echo "用法: $0 install|remove" >&2; exit 2 ;;
esac
