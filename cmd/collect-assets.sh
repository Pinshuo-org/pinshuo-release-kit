#!/usr/bin/env bash
# Find exactly one file matching a glob, copy it to the destination directory (optionally renamed)
#
# Usage: release collect-assets --dest DIR [--label TEXT] [--rename NAME] GLOB...
#
# The files matched by all GLOBs together must be exactly one; too many or too few fails.
# This way, a change in the build output name (or an extra debug package) is noticed at once, instead of silently missing or over-uploading a file.
# --rename renames the copied file to NAME (NAME must not contain a slash). --label is only used in error messages; default asset.
# Pass GLOBs quoted; this command expands them.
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
