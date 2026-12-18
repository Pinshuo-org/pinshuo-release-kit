#!/usr/bin/env bash
# Generate SHA256SUMS for the files in a directory
#
# Usage: release checksums --dir DIR [--out NAME] PATTERN...
#
# Match PATTERN (pass it quoted; this command expands it) against files in DIR, and write the checksums to DIR/NAME (default SHA256SUMS).
# Fails if any PATTERN matches no file, so the list cannot silently miss a whole group of files.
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
