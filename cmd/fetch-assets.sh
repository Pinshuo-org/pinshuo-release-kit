#!/usr/bin/env bash
# 把发布上匹配的资产下载到目录;没有也不算失败
#
# 用法: release fetch-assets --dir DIR --pattern PATTERN... (--tag TAG | --all-published)
#
# --tag TAG          只从这个发布下载。
# --all-published    从所有已正式发布(非草稿、非预发布)的发布下载,例如收齐历史版本的 deb 来重建 APT 仓库。
# 某个发布里没有匹配的资产时只打一行提示,继续下一个;只有参数错误或平台命令失败才返回非 0。
# 下载完后打印目录内容。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

dir=""
tag=""
all=0
patterns=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    --pattern) patterns+=("${2:?--pattern needs a value}"); shift 2 ;;
    --tag) tag="${2:?--tag needs a value}"; shift 2 ;;
    --all-published) all=1; shift ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "fetch-assets: unknown option '$1'" ;;
  esac
done

[ -n "$dir" ] && [ "${#patterns[@]}" -gt 0 ] || die "fetch-assets: --dir and at least one --pattern are required"
{ [ -n "$tag" ] || [ "$all" = 1 ]; } || die "fetch-assets: give --tag or --all-published"
{ [ -n "$tag" ] && [ "$all" = 1 ]; } && die "fetch-assets: --tag and --all-published are exclusive"

load_host
mkdir -p "$dir"
tags=()
if [ "$all" = 1 ]; then
  while IFS= read -r t; do [ -n "$t" ] && tags+=("$t"); done < <(host_release_tags)
else
  tags=("$tag")
fi

for t in "${tags[@]}"; do
  host_asset_download "$t" "$dir" "${patterns[@]}" 2>/dev/null || echo "nothing matching in $t"
done
ls -l "$dir"
