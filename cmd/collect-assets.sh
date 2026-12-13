#!/usr/bin/env bash
# 按通配符找到恰好一个文件,复制到目标目录(可改名)
#
# 用法: release collect-assets --dest DIR [--label TEXT] [--rename NAME] GLOB...
#
# 所有 GLOB 匹配到的文件合起来必须恰好一个,多了或少了都失败;
# 这样构建产物的名字变了(或多出调试包)时会立刻发现,而不是悄悄漏掉或多传。
# --rename 把复制后的文件改成 NAME(NAME 里不能有斜杠)。--label 只用在报错里,默认 asset。
# GLOB 要加引号传进来,由本命令展开。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

dest=""
label="asset"
rename=""
globs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dest) dest="${2:?--dest needs a directory}"; shift 2 ;;
    --label) label="${2:?--label needs text}"; shift 2 ;;
    --rename) rename="${2:?--rename needs a name}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    --) shift; globs+=("$@"); break ;;
    -*) die "collect-assets: unknown option '$1'" ;;
    *) globs+=("$1"); shift ;;
  esac
done

[ -n "$dest" ] || die "collect-assets: --dest is required"
[ "${#globs[@]}" -gt 0 ] || die "collect-assets: at least one GLOB is required"
case "$rename" in */*) die "collect-assets: --rename must not contain '/'" ;; esac

shopt -s nullglob
matches=()
for g in "${globs[@]}"; do
  # shellcheck disable=SC2206
  expanded=($g)
  for f in "${expanded[@]}"; do
    [ -f "$f" ] && matches+=("$f")
  done
done

[ "${#matches[@]}" = 1 ] || die "Expected exactly one $label, found ${#matches[@]} (${globs[*]})"

mkdir -p "$dest"
cp "${matches[0]}" "$dest/${rename:-$(basename "${matches[0]}")}"
ls -l "$dest"
