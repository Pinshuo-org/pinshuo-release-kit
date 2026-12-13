#!/usr/bin/env bash
# 校验标签,算出版本号和检出用的 ref
#
# 用法: release meta [--tag TAG] [--output FILE]
#
# 有 TAG:必须符合 RELEASE_TAG_RE(默认 ^v[0-9]+\.[0-9]+\.[0-9]+$),并且发布已经存在
#        (草稿也行;这里不创建发布)。输出 tag=TAG、version=去掉 v 的版本号、ref=refs/tags/TAG。
# 无 TAG:只构建,不碰发布。输出 tag=(空)、version=0.0.0-dev、ref=当前提交(GITHUB_SHA 或 HEAD)。
# 输出是 key=value 行,写到 --output 指定的文件(追加,例如 "$GITHUB_OUTPUT"),不指定就打印。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

tag=""
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --tag) tag="${2-}"; shift 2 ;;
    --output) out="${2:?--output needs a file}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "meta: unknown option '$1'" ;;
  esac
done

emit() {
  if [ -n "$out" ]; then cat >>"$out"; else cat; fi
}

if [ -z "$tag" ]; then
  echo "No tag: build only, no release is touched." >&2
  ref="${GITHUB_SHA:-$(git rev-parse HEAD)}"
  printf 'tag=\nversion=0.0.0-dev\nref=%s\n' "$ref" | emit
  exit 0
fi

tag_re="${RELEASE_TAG_RE:-^v[0-9]+\.[0-9]+\.[0-9]+\$}"
[[ "$tag" =~ $tag_re ]] || die "Expected a tag matching $tag_re, got '$tag'"

load_host
host_release_exists "$tag" || die "No release for $tag. Draft it first."
printf 'tag=%s\nversion=%s\nref=refs/tags/%s\n' "$tag" "${tag#v}" "$tag" | emit
