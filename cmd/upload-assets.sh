#!/usr/bin/env bash
# 把目录里的文件挂到发布上(同名替换)
#
# 用法: release upload-assets --tag TAG (--dir DIR | --file FILE...)
#
# --dir:上传 DIR 里的所有普通文件,DIR 里没有文件就失败。--file(可重复):只上传指定的文件。
# 具体怎么上传由发布平台适配层决定。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

tag=""
dir=""
files=()
while [ $# -gt 0 ]; do
  case "$1" in
    --tag) tag="${2:?--tag needs a value}"; shift 2 ;;
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    --file) files+=("${2:?--file needs a path}"); shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "upload-assets: unknown option '$1'" ;;
  esac
done

[ -n "$tag" ] || die "upload-assets: --tag is required"
if [ -n "$dir" ]; then
  [ -d "$dir" ] || die "upload-assets: $dir is not a directory"
  while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$dir" -maxdepth 1 -type f -print0 | sort -z)
fi
[ "${#files[@]}" -gt 0 ] || die "upload-assets: give --dir with files in it, or --file"
for f in "${files[@]}"; do [ -f "$f" ] || die "upload-assets: $f is not a file"; done

load_host
host_asset_upload "$tag" "${files[@]}"
