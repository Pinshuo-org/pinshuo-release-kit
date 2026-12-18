#!/usr/bin/env bash
# GitHub adapter: operates releases with the gh command. Load with source.
#
# Convention: to use another release platform, write a lib/host-<name>.sh that provides the functions below,
# and select it with RELEASE_HOST=<name>. Subcommands only call these functions, never gh directly.
#
#   host_release_exists TAG          If the release exists (drafts count), prints one line and returns 0; otherwise returns non-zero
#   host_release_summary TAG         Prints one line: "URL draft=whether it is a draft"
#   host_asset_names TAG             Prints one asset name per line
#   host_asset_download TAG DIR PATTERN...   Downloads matching assets to DIR (overwriting same-named files)
#   host_asset_upload TAG FILE...    Uploads files to the release (replacing same-named assets)
#   host_release_tags                Prints one published (not draft, not pre-release) tag per line, newest first
#
# gh logs in with GH_TOKEN and uses GH_REPO to choose the repository (owner/name).

host_release_exists() {
  gh release view "$1" --json tagName,isDraft \
    --jq '"release \(.tagName): draft=\(.isDraft)"'
}

host_release_summary() {
  gh release view "$1" --json isDraft,url --jq '"\(.url) draft=\(.isDraft)"'
}

host_asset_names() {
  gh release view "$1" --json assets --jq '.assets[].name'
}

host_asset_download() {
  local tag="$1" dir="$2"
  shift 2
  local args=() p
  for p in "$@"; do
    args+=(--pattern "$p")
  done
  gh release download "$tag" --dir "$dir" "${args[@]}" --clobber
}

host_asset_upload() {
  local tag="$1"
  shift
  gh release upload "$tag" "$@" --clobber
}

host_release_tags() {
  gh release list --limit 200 --json tagName,isDraft,isPrerelease \
    --jq '.[] | select(.isDraft | not) | select(.isPrerelease | not) | .tagName'
}
