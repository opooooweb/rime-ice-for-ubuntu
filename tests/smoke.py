# 冒烟测试的检查部分，由 tests/smoke.sh 在隔离的 D-Bus 会话里运行。
# 通过 fcitx5 的 D-Bus 接口建两个输入窗口、发按键，检查：
#   打字上屏、Lua 组件、Ctrl+Space / 左 Shift / Ctrl+Shift+4 切换、
#   切换提示（中/繁/英）、托盘图标、托盘菜单的内容和点击，
#   以及从菜单改选项/方案时所有窗口一起生效、各窗口的中/英互不影响，
#   方案（菜单或 F4 选的）对新窗口、重新部署后也保持；
#   菜单图标用 symbolic（跟随菜单文字颜色）；重启 fcitx5 后托盘用新名字、旧名字没人占用
#  （GNOME 的托盘扩展才会删掉旧图标，不会越重启越多）。
import datetime, sys, time
import dbus, dbus.mainloop.glib
from gi.repository import GLib

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
SNI_FILE = sys.argv[1]
F = 'org.fcitx.Fcitx5'
bus = dbus.SessionBus()
failures = []


def pump(sec):
    end = time.time() + sec
    ctx = GLib.MainContext.default()
    while time.time() < end:
        while ctx.pending():
            ctx.iteration(False)
        time.sleep(0.02)


def wait_for(fn, timeout):
    end = time.time() + timeout
    while time.time() < end:
        try:
            value = fn()
            if value:
                return value
        except dbus.DBusException:
            pass
        pump(0.2)
    return fn()


if not wait_for(lambda: bus.name_has_owner(F), 20):
    sys.exit('fcitx5 没有启动')

im = dbus.Interface(bus.get_object(F, '/org/freedesktop/portal/inputmethod'),
                    'org.fcitx.Fcitx.InputMethod1')


class Window:
    """一个输入窗口（fcitx5 的输入上下文），记录它收到的切换提示和上屏文字"""

    def __init__(self, name):
        path, _ = im.CreateInputContext([('program', name)])
        obj = bus.get_object(F, path)
        self.ic = dbus.Interface(obj, 'org.fcitx.Fcitx.InputContext1')
        self.aux, self.commits, self.candidates = [], [], []
        obj.connect_to_signal('UpdateClientSideUI', self._on_ui,
                              dbus_interface='org.fcitx.Fcitx.InputContext1')
        obj.connect_to_signal('CommitString', lambda s: self.commits.append(str(s)),
                              dbus_interface='org.fcitx.Fcitx.InputContext1')
        self.ic.SetCapability(dbus.UInt64(1 << 39))  # ClientSideInputPanel：切换提示通过信号发给我们

    def _on_ui(self, preedit, cursor, auxup, auxdown, cands, *rest):
        text = ''.join(str(x[0]) for x in auxup)
        if text:
            self.aux.append(text)
        self.candidates = [str(c[1]) for c in cands]


win_a, win_b = Window('smoke-a'), Window('smoke-b')
cur = win_a
cur.ic.FocusIn()


def focus(win):
    """像用户切换窗口一样：旧窗口失去焦点，新窗口获得焦点"""
    global cur
    cur.ic.FocusOut()
    win.ic.FocusIn()
    cur = win
    pump(0.3)


def key(sym, state=0, release=False):
    return bool(cur.ic.ProcessKeyEvent(dbus.UInt32(sym), dbus.UInt32(0), dbus.UInt32(state),
                                       release, dbus.UInt32(0)))


def tap(sym, state=0, release_state=None):
    key(sym, state)
    key(sym, state if release_state is None else release_state, True)


def type_text(text):
    for ch in text:
        tap(ord(ch))


def typed(text):
    """在当前窗口打拼音再按空格，返回上屏的文字"""
    cur.commits.clear()
    type_text(text)
    tap(0x20)
    wait_for(lambda: cur.commits, 3)
    return ''.join(cur.commits)


# ---- 托盘（StatusNotifierItem + DBusMenu）----
def sni():
    name = open(SNI_FILE).read().strip()
    return bus.get_object(name, '/StatusNotifierItem'), bus.get_object(name, '/MenuBar')


def icon():
    item, _ = sni()
    return str(item.Get('org.kde.StatusNotifierItem', 'IconName', dbus_interface=dbus.PROPERTIES_IFACE))


class Tray:
    """按 GNOME 的 AppIndicator 扩展（ubuntu-appindicators）的方式读菜单：
    打开菜单时只用 GetLayout 取结构（只要 type、children-display），
    只有第一次见到的菜单项 id 才用 GetGroupProperties 取文字和选中状态，见过的沿用缓存；
    不再出现的 id 从缓存里删掉。所以这里看到的就是用户在 GNOME 里看到的。"""

    def __init__(self):
        self.props = {}
        self.tree = (0, {}, [])

    def _menu(self):
        return dbus.Interface(sni()[1], 'com.canonical.dbusmenu')

    def _refresh(self, m, about_id):
        if not m.AboutToShow(about_id):
            return
        _, self.tree = m.GetLayout(0, -1, dbus.Array(['type', 'children-display'], signature='s'))
        ids = []

        def walk(node):
            ids.append(int(node[0]))
            for child in node[2]:
                walk(child)
        walk(self.tree)
        new = [i for i in ids if i and i not in self.props]
        if new:
            for nid, props in m.GetGroupProperties(dbus.Array(new, signature='i'),
                                                   dbus.Array([], signature='s')):
                self.props[int(nid)] = dict(props)
        self.props = {i: p for i, p in self.props.items() if i in ids}

    def _items(self, node=None, parent=''):
        """展开成 [(父菜单标题, 标题, 是否选中, id)]，文字和选中状态来自缓存"""
        node = self.tree if node is None else node
        nid = int(node[0])
        props = self.props.get(nid, {})
        label = str(props.get('label', ''))
        out = []
        if nid:
            out.append((parent, label, int(props.get('toggle-state', 0)) == 1, nid))
        for child in node[2]:
            out += self._items(child, label if nid else '')
        return out

    def icon_of(self, label):
        """按标题找菜单项，返回它的图标名（来自缓存的属性）"""
        self.show()
        for _, l, _, nid in self._items():
            if l == label:
                return str(self.props.get(nid, {}).get('icon-name', ''))
        return None

    def _event(self, m, nid, what):
        m.Event(nid, what, dbus.Int32(0, variant_level=1), dbus.UInt32(0))

    def show(self):
        """打开菜单、依次展开每个子菜单再关闭，返回看到的内容"""
        m = self._menu()
        self._event(m, 0, 'opened')
        self._refresh(m, 0)
        for _, _, _, nid in [x for x in self._items() if self._has_children(x[3])]:
            self._event(m, nid, 'opened')
            self._refresh(m, nid)
            self._event(m, nid, 'closed')
        self._event(m, 0, 'closed')
        return self._items()

    def _has_children(self, nid):
        def find(node):
            if int(node[0]) == nid:
                return node
            for child in node[2]:
                hit = find(child)
                if hit is not None:
                    return hit
        node = find(self.tree)
        return node is not None and len(node[2]) > 0

    def click(self, label):
        # 和扩展一样：打开菜单、展开所在子菜单、点击，随后菜单马上关闭（紧接着发“closed”）；
        # 点托盘时正在打字的窗口已经失去焦点
        m = self._menu()
        cur.ic.FocusOut()
        self._event(m, 0, 'opened')
        self._refresh(m, 0)
        entries = self._items()
        parent = next((p for p, l, _, _ in entries if l == label), None)
        parent_id = next((i for _, l, _, i in entries if parent and l == parent), None)
        if parent_id:
            self._event(m, parent_id, 'opened')
            self._refresh(m, parent_id)
            entries = self._items()
        nid = next((i for _, l, _, i in entries if l == label), None)
        if nid is None:
            self._event(m, 0, 'closed')
            cur.ic.FocusIn()
            raise AssertionError(f'菜单里没有“{label}”')
        self._event(m, nid, 'clicked')
        self._event(m, 0, 'closed')
        if parent_id:
            self._event(m, parent_id, 'closed')
        pump(0.5)
        cur.ic.FocusIn()
        pump(0.3)


tray = Tray()


def menu_items():
    return tray.show()


def title():
    return next((label for _, label, _, _ in menu_items() if ' · ' in label), None)


def click(label):
    tray.click(label)


def click_any(*labels):
    labels_now = [l for _, l, _, _ in menu_items()]
    click(next(l for l in labels if l in labels_now))


def pick_schema_with_f4(name):
    """按 F4 打开 Rime 的方案选单，翻页找到方案后按数字选中"""
    tap(0xffc1)
    for _ in range(5):
        wait_for(lambda: cur.candidates, 3)
        hit = [i for i, c in enumerate(cur.candidates) if name in c]
        if hit:
            tap(ord('1') + hit[0])
            pump(0.5)
            return True
        tap(0xff56)  # Page_Down
        pump(0.3)
    tap(0xff1b)
    return False


def check(name, got, want):
    ok = got == want
    print(f'{"✓" if ok else "✗"} {name}: {got!r}' + ('' if ok else f'（应为 {want!r}）'))
    if not ok:
        failures.append(name)


def expect(name, fn, want, timeout=5):
    check(name, wait_for(lambda: fn() == want and want, timeout) or fn(), want)


def popup_after(action):
    cur.aux.clear()
    action()
    wait_for(lambda: cur.aux, 3)
    return cur.aux[-1] if cur.aux else None


# ---- 等 Rime 部署完（第一次要编译词库，部署时按键不会被处理）----
start = time.time()
if not wait_for(lambda: key(ord('a')) and (tap(0xff1b) or True), 600):
    sys.exit('Rime 一直没有部署完成')
print(f'Rime 部署完成，用时 {time.time() - start:.0f} 秒')
wait_for(lambda: open(SNI_FILE).read().strip(), 10)
pump(1.5)

# ---- 打字 ----
check('打 nihao 上屏', typed('nihao'), '你好')
check('打 rq 上屏今天日期（Lua 组件）', typed('rq')[:4], str(datetime.date.today().year))

# ---- 菜单内容 ----
expect('托盘图标（中）', icon, 'fcitx-rime')
expect('菜单标题', title, '中文 · 雾凇拼音')
entries = {(p, l): c for p, l, c, _ in menu_items()}
check('菜单：方案子菜单里没有中文/英文',
      [l for p, l in entries if p == '中文 · 雾凇拼音' and l in ('中文', '英文')], [])
check('菜单：雾凇拼音已选中', entries.get(('中文 · 雾凇拼音', '雾凇拼音')), True)
check('菜单：小鹤双拼', ('中文 · 雾凇拼音', '小鹤双拼') in entries, True)
check('菜单：选项子菜单',
      [l for p, l in entries if p == '选项'], ['繁体输出', '英文标点', '全角字符', 'Emoji 候选'])
labels = [l for _, l in entries]
check('菜单：有“备份词库”', '备份词库' in labels, True)
check('菜单：没有“同步”', any(l in ('同步', 'Synchronize') for l in labels), False)

# ---- 快捷键切换：提示、图标、菜单标题 ----
check('左 Shift → 提示', popup_after(lambda: tap(0xffe1, 0, 1)), '英')
expect('左 Shift → 图标', icon, 'fcitx-rime-latin')
expect('左 Shift → 菜单标题', title, '英文 · 雾凇拼音')
check('Ctrl+Space → 提示', popup_after(lambda: tap(0x20, 4)), '中')
expect('Ctrl+Space → 图标', icon, 'fcitx-rime')
check('Ctrl+Space → 提示', popup_after(lambda: tap(0x20, 4)), '英')
check('Ctrl+Space → 提示', popup_after(lambda: tap(0x20, 4)), '中')
check('Ctrl+Shift+4 → 提示', popup_after(lambda: tap(0x24, 5)), '繁')
expect('Ctrl+Shift+4 → 图标', icon, 'fcitx-rime-trad')
expect('Ctrl+Shift+4 → 菜单标题', title, '繁体中文 · 雾凇拼音')
check('繁体时左 Shift → 提示', popup_after(lambda: tap(0xffe1, 0, 1)), '英')
check('再按左 Shift 回到繁体 → 提示', popup_after(lambda: tap(0xffe1, 0, 1)), '繁')
check('Ctrl+Shift+4 回到简体 → 提示', popup_after(lambda: tap(0x24, 5)), '中')

# ---- 菜单点击：对所有窗口生效（在窗口 A 里点，到窗口 B 里检查）----
check('窗口 B：打 guojia（简体）', (focus(win_b), typed('guojia'))[1], '国家')
focus(win_a)
click('繁体输出'); expect('点“繁体输出” → 窗口 A 图标', icon, 'fcitx-rime-trad')
check('“繁体输出”已选中', dict(((p, l), c) for p, l, c, _ in menu_items()).get(('选项', '繁体输出')), True)
focus(win_b)
expect('窗口 B 也变成繁体：图标', icon, 'fcitx-rime-trad')
check('窗口 B 也变成繁体：打 guojia', typed('guojia'), '國家')
click('繁体输出'); expect('在窗口 B 再点“繁体输出” → 图标', icon, 'fcitx-rime')
focus(win_a)
expect('窗口 A 也回到简体：图标', icon, 'fcitx-rime')
check('窗口 A 也回到简体：打 guojia', typed('guojia'), '国家')

# ---- 各窗口的中/英互不影响；换方案时也保持 ----
focus(win_b)
check('窗口 B 左 Shift → 提示', popup_after(lambda: tap(0xffe1, 0, 1)), '英')
focus(win_a)
expect('窗口 A 仍是中文：图标', icon, 'fcitx-rime')
click('小鹤双拼'); expect('点“小鹤双拼” → 窗口 A 菜单标题', title, '中文 · 小鹤双拼')
focus(win_b)
expect('窗口 B 也换成小鹤双拼，仍是英文：菜单标题', title, '英文 · 小鹤双拼')
check('窗口 B 左 Shift → 提示', popup_after(lambda: tap(0xffe1, 0, 1)), '中')
click('雾凇拼音'); expect('点“雾凇拼音” → 窗口 B 菜单标题', title, '中文 · 雾凇拼音')
focus(win_a)
expect('窗口 A 也换回雾凇拼音：菜单标题', title, '中文 · 雾凇拼音')

# ---- 方案对新窗口、重新部署后保持；F4 选的方案也同步到所有窗口 ----
click('搜狗双拼'); expect('点“搜狗双拼” → 菜单标题', title, '中文 · 搜狗双拼')
win_c = Window('smoke-c')
focus(win_c)
expect('之后新开的窗口 C 也是搜狗双拼', title, '中文 · 搜狗双拼')
focus(win_a)
click_any('重新部署', 'Deploy')
wait_for(lambda: key(ord('a')) and (tap(0xff1b) or True), 300)
pump(1)
expect('重新部署后仍是搜狗双拼', title, '中文 · 搜狗双拼')
check('窗口 A 按 F4 选“雾凇拼音”', pick_schema_with_f4('雾凇拼音'), True)
expect('窗口 A → 菜单标题', title, '中文 · 雾凇拼音')
focus(win_b)
expect('窗口 B 也跟着换回雾凇拼音', title, '中文 · 雾凇拼音')
check('窗口 B 打 nihao', typed('nihao'), '你好')

# ---- 菜单图标：symbolic，GNOME 按菜单文字颜色上色 ----
im_label = next((l for p, l, _, _ in menu_items() if not p and l in ('中州韻', '中州韵', 'Rime')), None)
check('菜单：输入法“%s”的图标' % im_label, tray.icon_of(im_label), 'fcitx-rime-symbolic')
check('菜单：标题项的图标', tray.icon_of(title()), 'fcitx-rime-symbolic')

# ---- 重启 fcitx5（和托盘里“重新启动”一样，在同一进程里 exec）----
old_sni = open(SNI_FILE).read().strip()
ctl = dbus.Interface(bus.get_object(F, '/controller'), 'org.fcitx.Fcitx.Controller1')
ctl.Restart()
new_sni = wait_for(lambda: (lambda n: n if n and n != old_sni else None)(open(SNI_FILE).read().strip()), 30)
check('重启后托盘换了新名字', bool(new_sni), True)
check('重启后旧托盘名字没人占用（GNOME 会删掉旧图标）', bus.name_has_owner(old_sni), False)
# 重启后原来的输入窗口都没了，没有窗口时托盘显示键盘图标是正常的；开一个新窗口再看
wait_for(lambda: bus.name_has_owner(F), 20)
im = dbus.Interface(bus.get_object(F, '/org/freedesktop/portal/inputmethod'),
                    'org.fcitx.Fcitx.InputMethod1')
cur = Window('smoke-after-restart')
cur.ic.FocusIn()
check('重启后新窗口的托盘图标', wait_for(lambda: icon() == 'fcitx-rime' and icon(), 60), 'fcitx-rime')

print()
if failures:
    print(f'失败 {len(failures)} 项: ' + '、'.join(failures))
    sys.exit(1)
print('全部通过')
