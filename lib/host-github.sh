#!/usr/bin/env bash
# GitHub 适配层:用 gh 命令操作发布(release)。用 source 加载。
#
# 约定:换一个发布平台,就写一份提供下面这些函数的 lib/host-<名字>.sh,
# 用 RELEASE_HOST=<名字> 选择。子命令只调用这些函数,不直接调用 gh。
#
#   host_release_exists TAG          发布存在(草稿也算)就打印一行说明并返回 0,否则返回非 0
#   host_release_summary TAG         打印一行 "地址 draft=是否草稿"
#   host_asset_names TAG             每行打印一个资产名
#   host_asset_download TAG DIR PATTERN...   把匹配的资产下载到 DIR(同名覆盖)
#   host_asset_upload TAG FILE...    上传文件到发布(同名替换)
#   host_release_tags                每行打印一个已正式发布(非草稿、非预发布)的标签,新的在前
#
# gh 用 GH_TOKEN 登录,用 GH_REPO 决定仓库(owner/name)。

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
