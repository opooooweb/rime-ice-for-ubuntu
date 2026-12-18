#!/usr/bin/env python3
"""本地定制：Ctrl+Space 在 Rime 内切换中/英；英文模式显示为“英”而不是“Ａ”。

用法: python3 -I apply-local.py <雾凇目录>

只有 fcitx5 里只剩 Rime 一个输入法时，fcitx5 才不会自己拦截 Ctrl+Space 和左 Shift，
所以 build.sh 同时提供只含 Rime 的 fcitx5 默认输入法列表 /etc/xdg/fcitx5/profile。
"""
import pathlib
import sys

p = pathlib.Path(sys.argv[1]) / 'default.yaml'
text = p.read_text(encoding='utf-8')
head, anchor = 'key_binder:\n', '  bindings:\n'
if text.count(head) != 1:
    sys.exit('default.yaml 的 key_binder 和预期不一致（雾凇可能已更新，需要重新检查）')
i = text.find(anchor, text.index(head))
if i < 0 or text.find('\n\n\n', text.index(head)) < i:
    sys.exit('default.yaml 的 key_binder/bindings 和预期不一致（雾凇可能已更新，需要重新检查）')
i += len(anchor)
add = ('    # [rime-ice-for-ubuntu] Ctrl+Space 切换中/英\n'
       '    - { when: always, accept: Control+space, toggle: ascii_mode }\n')
p.write_text(text[:i] + add + text[i:], encoding='utf-8')
print('default.yaml: 已加入 Ctrl+Space 切换中/英')

# 英文模式的名字：雾凇写的是全角“Ａ”，fcitx5 菜单和切换时的候选栏提示都显示它，改成“英”
old = '  - name: ascii_mode\n    states: [ 中, Ａ ]\n'
new = '  - name: ascii_mode\n    states: [ 中, 英 ]\n'
# 只改用“中/Ａ”的方案；melt_eng 这类英文辅助方案用 ASCII-OFF/ON，不动它
changed = []
for schema in sorted(p.parent.glob('*.schema.yaml')):
    text = schema.read_text(encoding='utf-8')
    if 'Ａ' not in text:
        continue
    if text.count(old) != 1:
        sys.exit(f'{schema.name} 的 ascii_mode 和预期不一致（雾凇可能已更新，需要重新检查）')
    schema.write_text(text.replace(old, new), encoding='utf-8')
    changed.append(schema.name)
if 'rime_ice.schema.yaml' not in changed:
    sys.exit('rime_ice.schema.yaml 的 ascii_mode 没有改到（雾凇可能已更新，需要重新检查）')
print(f'{len(changed)} 个方案: 英文模式显示为“英”')
