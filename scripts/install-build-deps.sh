#!/bin/sh
# 安装打包需要的软件（Ubuntu 22.04）。本机和 GitHub Actions 都用这一份。
# 用法: sudo scripts/install-build-deps.sh
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends \
    ca-certificates git xz-utils patch \
    python3 python3-pil python3-fonttools fonts-noto-cjk \
    dpkg-dev cmake g++ make pkg-config gettext extra-cmake-modules \
    libfcitx5core-dev fcitx5-modules-dev librime-dev
