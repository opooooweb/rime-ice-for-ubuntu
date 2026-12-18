#!/bin/bash
# 发布新版本：检查后给当前提交打标签并推送，GitHub Actions 会构建、测试并发布到 Releases。
# 用法: scripts/release.sh
# 发布前先改 build.sh 顶部的 REVISION（同一个雾凇提交再发布 +1），提交并推送到 main。
set -euo pipefail
cd "$(dirname "$0")/.."

tag=$(./build.sh --print-tag)
version=$(./build.sh --print-version)
die() { echo "$*" >&2; exit 1; }

[ -z "$(git status --porcelain)" ] || die "工作区有未提交的改动，先提交"
[ "$(git branch --show-current)" = main ] || die "请在 main 分支上发布"
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "本地 main 和 origin/main 不一致，先 git push / git pull"
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null ||
   git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null; then
    die "标签 $tag 已存在。同一个雾凇提交再次发布，请先把 build.sh 里的 REVISION 加 1"
fi

echo "将发布 $tag（deb 版本 $version），提交 $(git log -1 --format='%h %s')"
read -r -p "确认发布？[y/N] " ok
[ "$ok" = y ] || die "已取消"
git tag -a "$tag" -m "rime-ice-for-ubuntu $version"
git push origin "$tag"
echo "已推送标签。查看进度: gh run watch，或打开仓库的 Actions 页面"
