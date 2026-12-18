#!/usr/bin/env bash
# Download the matching assets of a release to a directory; having none is not a failure
#
# Usage: release fetch-assets --dir DIR --pattern PATTERN... (--tag TAG | --all-published)
#
# --tag TAG          Download only from this release.
# --all-published    Download from all published releases (not drafts or pre-releases), e.g. to collect all past debs to rebuild an APT repository.
# If a release has no matching asset, print one line and continue with the next; only argument errors or platform command failures return non-zero.
# Prints the directory contents after downloading.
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
