#!/usr/bin/env bash
# Attach the files in a directory to a release (same-named assets are replaced)
#
# Usage: release upload-assets --tag TAG (--dir DIR | --file FILE...)
#
# --dir: uploads all regular files in DIR; fails if DIR has no files. --file (repeatable): uploads only the given files.
# How the upload is done is decided by the release platform adapter.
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
