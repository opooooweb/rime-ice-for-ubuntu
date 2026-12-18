#!/bin/sh
# 安装冒烟测试需要的软件（Ubuntu 22.04）。deb 自己的依赖由 apt install ./dist/install.deb 带上。
# 用法: sudo scripts/install-test-deps.sh
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends dbus python3-dbus python3-gi
