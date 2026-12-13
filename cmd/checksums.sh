#!/usr/bin/env bash
# 为目录里的文件生成 SHA256SUMS
#
# 用法: release checksums --dir DIR [--out NAME] PATTERN...
#
# 在 DIR 里按 PATTERN(加引号传进来,由本命令展开)匹配文件,把校验和写到 DIR/NAME(默认 SHA256SUMS)。
# 任何一个 PATTERN 一个文件都没匹配到就失败,避免清单悄悄少了一类文件。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

dir=""
name="SHA256SUMS"
patterns=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    --out) name="${2:?--out needs a name}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    --) shift; patterns+=("$@"); break ;;
    -*) die "checksums: unknown option '$1'" ;;
    *) patterns+=("$1"); shift ;;
  esac
done

[ -n "$dir" ] || die "checksums: --dir is required"
[ -d "$dir" ] || die "checksums: $dir is not a directory"
[ "${#patterns[@]}" -gt 0 ] || die "checksums: at least one PATTERN is required"

cd "$dir"
shopt -s nullglob
files=()
for p in "${patterns[@]}"; do
  # shellcheck disable=SC2206
  expanded=($p)
  [ "${#expanded[@]}" -gt 0 ] || die "checksums: no file matches '$p' in $dir"
  files+=("${expanded[@]}")
done

sha256sum -- "${files[@]}" >"$name"
cat "$name"
