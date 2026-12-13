#!/usr/bin/env bash
# 把目录里的文件挂到发布上(同名替换)
#
# 用法: release upload-assets --tag TAG --dir DIR
#
# 上传 DIR 里的所有普通文件。DIR 里没有文件就失败。具体怎么上传由发布平台适配层决定。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

tag=""
dir=""
while [ $# -gt 0 ]; do
  case "$1" in
    --tag) tag="${2:?--tag needs a value}"; shift 2 ;;
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "upload-assets: unknown option '$1'" ;;
  esac
done

[ -n "$tag" ] && [ -n "$dir" ] || die "upload-assets: --tag and --dir are required"
[ -d "$dir" ] || die "upload-assets: $dir is not a directory"

files=()
while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$dir" -maxdepth 1 -type f -print0 | sort -z)
[ "${#files[@]}" -gt 0 ] || die "upload-assets: no files in $dir"

load_host
host_asset_upload "$tag" "${files[@]}"
