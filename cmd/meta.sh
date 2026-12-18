#!/usr/bin/env bash
# Validate the tag, and work out the version and the ref to check out
#
# Usage: release meta [--tag TAG] [--output FILE]
#
# With TAG: it must match RELEASE_TAG_RE (default ^v[0-9]+\.[0-9]+\.[0-9]+$), and the release must already exist
#        (a draft is fine; this does not create the release). Outputs tag=TAG, version=TAG without the v, ref=refs/tags/TAG.
# Without TAG: build only, the release is not touched. Outputs tag= (empty), version=0.0.0-dev, ref=the current commit (GITHUB_SHA or HEAD).
# Output is key=value lines, written to the file given by --output (appended, e.g. "$GITHUB_OUTPUT"); printed if --output is not given.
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
