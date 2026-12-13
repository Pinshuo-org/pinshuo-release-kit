#!/usr/bin/env bash
# 让 Fedora COPR 从标签构建 RPM,并等结果
#
# 用法: release publish-copr --clone-url URL --commit REF --spec PATH
#
# 环境变量:COPR_CONFIG(copr-cli 配置文件的内容)和 COPR_PROJECT(owner/project)。缺任何一个就打通知并以 0 退出(跳过)。
# 把配置写到 ~/.config/copr(权限 600),用 pipx 装 copr-cli,再按 git 方式提交构建:COPR 克隆 URL,
# 在 REF 上用仓库的 .copr/Makefile 做源码 RPM(make_srpm),按 PATH 的 spec 构建。构建失败时本命令失败。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

clone_url=""
commit=""
spec=""
while [ $# -gt 0 ]; do
  case "$1" in
    --clone-url) clone_url="${2:?--clone-url needs a value}"; shift 2 ;;
    --commit) commit="${2:?--commit needs a value}"; shift 2 ;;
    --spec) spec="${2:?--spec needs a path}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "publish-copr: unknown option '$1'" ;;
  esac
done
[ -n "$clone_url" ] && [ -n "$commit" ] && [ -n "$spec" ] || die "publish-copr: --clone-url, --commit and --spec are required"

require_env "the COPR build" COPR_CONFIG COPR_PROJECT || exit 0

mkdir -p "$HOME/.config"
(umask 077; printf '%s\n' "$COPR_CONFIG" >"$HOME/.config/copr")
pipx install copr-cli >/dev/null
copr-cli buildscm --clone-url "$clone_url" --commit "$commit" \
  --type git --method make_srpm --spec "$spec" "$COPR_PROJECT"
