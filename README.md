# rime-ice-for-ubuntu

把[雾凇拼音](https://github.com/iDvel/rime-ice)打成一个可以直接安装的 deb，给 **Ubuntu 22.04 + fcitx5** 用。

装上之后：

- 雾凇拼音装进 Rime 共享目录 `/usr/share/rime-data`，并带有让它能在 Ubuntu 22.04 自带的 librime 1.7.3 上运行的兼容补丁（`apply-compat.py`）
- 中英切换用 **Ctrl+Space** 或 **左 Shift**，全部在 Rime 里完成。fcitx5 的默认输入法列表只有 Rime，所以不会切到“键盘”
- 切换提示和托盘图标显示 **中 / 繁 / 英**。托盘菜单标题显示当前状态（如“中文 · 雾凇拼音”），子菜单是方案列表；“选项”子菜单有繁体输出、英文标点、全角字符、Emoji 候选；“同步”改名为“备份词库”。这部分靠改过的 fcitx5-rime 插件实现，见 `fcitx5-rime/rime-ice-for-ubuntu.patch`
- 托盘菜单里的图标用 symbolic 图标，跟随菜单文字颜色（浅色菜单里是深色，悬停也看得清）
- 修过的 fcitx5 托盘模块：fcitx5“重新启动”后 GNOME 顶栏不会多出旧的托盘图标（见 `fcitx5/notificationitem.patch`）
- 中/英每个窗口各自记，用快捷键切换。托盘菜单里改的选项、以及方案（托盘菜单或 F4 选的）对所有窗口一起生效；方案会记住，新窗口、重新部署和重启后都保持
- 登录桌面时自动启动 fcitx5。全新安装的 Ubuntu 22.04 使用默认输入法配置时，无需手动设置环境变量。

## 安装

从 [Releases](../../releases) 下载最新的 `rime-ice-for-ubuntu_*_amd64.deb`，然后：

```
sudo apt install ./rime-ice-for-ubuntu_*_amd64.deb
```

首次安装后请**注销并重新登录**。如果以前配置过输入法，或某些应用无法输入中文，建议先以当前用户运行 Ubuntu 的输入法配置命令，再注销并重新登录。

```sh
im-config -n fcitx5
```

升级后可在托盘菜单里选“重新启动”fcitx5 来加载新插件。

- 只适用于 Ubuntu 22.04 amd64，依赖 `fcitx5-rime (= 5.0.11-1)` 和 `fcitx5-modules (= 5.0.14-1)`
- 以前配置过 fcitx5 的用户，需要在 fcitx5 设置里删掉“键盘 - 英语(美国)”，只留 Rime
- 若 GNOME 中的旧 IBus 输入源与 fcitx5 冲突，请在系统“设置 → 键盘 → 输入源”里移除该 IBus 输入源
- 装过旧包名 `rime-ice-local` 的，先 `sudo apt remove rime-ice-local` 再安装（新包声明了替换旧包，但这条升级路径还没测过）

### 登录与卸载

`systemd --user`、X11 和 Wayland 登录脚本共用同一个环境变量生成器 `/usr/lib/systemd/user-environment-generators/90-rime-ice-for-ubuntu`。只有以下条件同时满足时，生成器才会提供 fcitx 环境变量：

- 没有可读的 `~/.xinputrc`。已用 `im-config` 选择输入法的用户继续由它管理。
- 系统没有 `/etc/X11/xinit/xinputrc`，或其中仅选择了 `default` 或 `fcitx5`。
- `XMODIFIERS`、`GTK_IM_MODULE`、`QT_IM_MODULE` 和 `CLUTTER_IM_MODULE` 都为空。

本包不再安装静态 `environment.d` 文件。`systemd --user` 会先处理 `~/.config/environment.d/` 和 `/etc/environment` 中的设置，再运行本包的生成器。如果用 `im-config -n ibus` 或 `im-config -n none` 切换了输入法，注销并重新登录后，本包也不会再向用户服务注入 fcitx 环境变量。

执行 `sudo apt remove rime-ice-for-ubuntu` 会恢复 fcitx5-rime、fcitx5-modules 和 rime-prelude 的原版文件，并移除本包的自动启动项、默认输入法列表和生成器。保留在 `/etc` 下的两个登录脚本随即失效，无需 purge。请注销并重新登录以刷新当前会话的环境变量。你自己用 `im-config` 做的选择会保留。

## 本地构建

```
sudo scripts/install-build-deps.sh   # 只需一次
./build.sh                           # 产物在 dist/
sudo apt install ./dist/install.deb
tests/smoke.sh                       # 可选：在隔离的 fcitx5 里检查（需要 sudo scripts/install-test-deps.sh）
scripts/ci-local.sh                  # 可选：在 Docker 的 Ubuntu 22.04 里跑一遍和 CI 相同的完整流程
```

## 发布

GitHub Actions（`.github/workflows/ci.yml`）在 Ubuntu 22.04 容器里构建、安装、跑冒烟测试、再卸载检查。推送到 main 和 PR 都会跑，deb 保存为构建产物；推送 `v*` 标签时还会发布到 Releases。

1. 改 `build.sh` 顶部的版本设置：
   - 只改了打包内容：`REVISION` 加 1
   - 升级雾凇：先审查新提交，再改 `RIME_ICE_SHA`，并把 `REVISION` 改回 1
2. 提交并推送到 main，等 CI 通过
3. 运行 `scripts/release.sh`：它会检查工作区和远端是否一致，打上 `v<雾凇提交日期>-<提交>-<修订号>` 标签并推送，Actions 随后发布

版本号格式：`<雾凇提交日期>+git.<提交>-<修订号>`，例如 `2026.12.14+git.a324536-5`，对应标签 `v2026.12.14-a324536-5`。

## 目录

| 路径 | 作用 |
|---|---|
| `build.sh` | 打包脚本，版本设置在顶部 |
| `apply-compat.py` | librime 1.7.3 兼容补丁 |
| `apply-local.py` | 本地定制：Ctrl+Space 切换，英文模式名改成“英” |
| `mkicons.py` | 生成托盘图标（中 / 繁 / 英） |
| `fcitx5-rime/` | fcitx5-rime 5.0.11 上游发布包、补丁、编译脚本 |
| `fcitx5/` | fcitx5 5.0.14 上游发布包、托盘模块补丁、只编译托盘模块的脚本 |
| `scripts/` | 安装依赖、本地跑 CI、发布 |
| `tests/` | 安装检查、冒烟测试 |

## 许可证

雾凇拼音为 GPL-3.0，fcitx5-rime 和 fcitx5 为 LGPL-2.1-or-later。修改后的插件和托盘模块对应的源码（上游发布包加补丁）分别在 `fcitx5-rime/` 和 `fcitx5/`；deb 的 `/usr/share/doc/rime-ice-for-ubuntu/` 里带有它们的许可证。
