#!/bin/bash
# 在本机 Docker 的 Ubuntu 22.04 容器里跑一遍和 GitHub Actions 相同的流程：
# 装依赖 → 打包 → 安装检查 → 冒烟测试 → 卸载检查。产物复制到 dist-ci/。
# 用法: scripts/ci-local.sh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist-ci
# 只送进容器会提交到 git 的文件（和 GitHub 上检出的一样，不含 src/、dist/）
git ls-files -z --cached --others --exclude-standard |
    tar -c --null -T - |
    docker run --rm -i -v "$PWD/dist-ci:/out" ubuntu:22.04 bash -euo pipefail -c '
    mkdir /work && tar -x -C /work --no-same-owner && cd /work
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -q >/dev/null
    apt-get install -y -q --no-install-recommends git ca-certificates >/dev/null </dev/null
    echo "== 安装编译依赖";  scripts/install-build-deps.sh >/dev/null
    echo "== 打包";          ./build.sh
    echo "== 安装检查";      tests/package-check.sh install >/tmp/install.log 2>&1 || { tail -40 /tmp/install.log; exit 1; }
                             grep "^[✓✗]" /tmp/install.log
    echo "== 冒烟测试";      scripts/install-test-deps.sh >/dev/null && tests/smoke.sh
    echo "== 卸载检查";      tests/package-check.sh remove 2>&1 | grep "^[✓✗]"
    cp dist/rime-ice-for-ubuntu_*.deb dist/SHA256SUMS /out/
    chown -R '"$(id -u):$(id -g)"' /out
'
echo "通过，产物在 dist-ci/"
