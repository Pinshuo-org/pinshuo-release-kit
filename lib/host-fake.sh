#!/usr/bin/env bash
# Fake adapter for tests: a release is the directory $FAKE_RELEASES/<tag>/ and its assets are the files in it;
# a file named .draft in the directory marks a draft. Same interface as lib/host-github.sh.

host_release_exists() {
  [ -d "$FAKE_RELEASES/$1" ] || return 1
  local draft=false
  [ -e "$FAKE_RELEASES/$1/.draft" ] && draft=true
  echo "release $1: draft=$draft"
}

host_release_summary() {
  local draft=false
  [ -e "$FAKE_RELEASES/$1/.draft" ] && draft=true
  echo "fake://$1 draft=$draft"
}

host_asset_names() {
  find "$FAKE_RELEASES/$1" -maxdepth 1 -type f ! -name '.draft' -printf '%f\n' | sort
}

host_asset_download() {
  local tag="$1" dir="$2"
  shift 2
  mkdir -p "$dir"
  local p f
  for p in "$@"; do
    # shellcheck disable=SC2231
    for f in "$FAKE_RELEASES/$tag"/$p; do
      [ -f "$f" ] && cp "$f" "$dir/"
    done
  done
  return 0
}

host_asset_upload() {
  local tag="$1"
  shift
  mkdir -p "$FAKE_RELEASES/$tag"
  cp "$@" "$FAKE_RELEASES/$tag/"
}

host_release_tags() {
  local d
  for d in "$FAKE_RELEASES"/*/; do
    [ -d "$d" ] || continue
    [ -e "${d}.draft" ] && continue
    [ -e "${d}.prerelease" ] && continue
    basename "$d"
  done | sort -rV
}
