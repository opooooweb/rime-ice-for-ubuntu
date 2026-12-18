#!/usr/bin/env python3
"""让雾凇拼音能跑在 Ubuntu 22.04 自带的 librime 1.7.3 和 librime-lua 上。

用法: python3 -I apply-compat.py <雾凇目录>

做三件事:
1. 方案文件里的 lua_xxx@*模块 改成 lua_xxx@模块（旧版 librime-lua 不认识 @*）
2. 生成 rime.lua，把方案用到的 Lua 模块注册成全局名字
3. lunar.lua 的 lunar.db 找不到时回退到共享目录（装进 /usr/share/rime-data 时需要）
"""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])

# 1. @* -> @
modules = set()
for schema in sorted(root.glob('*.schema.yaml')):
    text = schema.read_text(encoding='utf-8')
    text = re.sub(r'(lua_[a-z]+)@\*', r'\1@', text)
    schema.write_text(text, encoding='utf-8')
    for line in text.splitlines():
        m = re.match(r'\s*-\s*lua_[a-z]+@([A-Za-z0-9_]+)', line)
        if m:
            modules.add(m.group(1))

# 2. rime.lua
for name in sorted(modules):
    if not (root / 'lua' / f'{name}.lua').is_file():
        sys.exit(f'找不到 Lua 模块 lua/{name}.lua')
(root / 'rime.lua').write_text(
    '-- 由 apply-compat.py 生成：旧版 librime-lua 通过全局名字查找组件\n'
    + ''.join(f'{n} = require("{n}")\n' for n in sorted(modules)),
    encoding='utf-8')

# 3. lunar.lua 回退到共享目录
lunar = root / 'lua' / 'lunar.lua'
old = "    env.db = ReverseDb( 'lua/lunar.db' )\n"
new = (
    "    -- [rime-ice-for-ubuntu] librime 1.7.3 的 ReverseDb 总在路径前拼上用户目录；\n"
    "    -- 用户目录没有 lunar.db 时，用 ../ 退回根目录再进入共享目录\n"
    "    local db_path = 'lua/lunar.db'\n"
    "    local fh = io.open( rime_api:get_user_data_dir() .. '/' .. db_path, 'rb' )\n"
    "    if fh then fh:close() else\n"
    "        local up = rime_api:get_user_data_dir():gsub( '[^/]+', '..' ):gsub( '^/', '' )\n"
    "        db_path = up .. rime_api:get_shared_data_dir() .. '/' .. db_path\n"
    "    end\n"
    "    env.db = ReverseDb( db_path )\n")
text = lunar.read_text(encoding='utf-8')
if text.count(old) != 1:
    sys.exit('lunar.lua 的内容和预期不一致，补丁没有应用（雾凇可能已更新，需要重新检查）')
lunar.write_text(text.replace(old, new), encoding='utf-8')

print(f'兼容补丁已应用：{len(modules)} 个 Lua 模块，lunar.lua 已修补')
