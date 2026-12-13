#!/usr/bin/env bash
# 各子命令共用的函数。用 source 加载,不要直接运行。
# 需要 RELEASE_KIT_ROOT(由 bin/release 设置)。

# GitHub Actions 里用注解格式,别处用普通文字。
err() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::error::%s\n' "$*" >&2
  else
    printf 'error: %s\n' "$*" >&2
  fi
}

notice() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::notice::%s\n' "$*" >&2
  else
    printf 'notice: %s\n' "$*" >&2
  fi
}

die() {
  err "$*"
  exit 1
}

# 加载发布平台适配层,提供 host_* 函数(见 lib/host-github.sh 的说明)。
load_host() {
  local host="${RELEASE_HOST:-github}"
  local file="$RELEASE_KIT_ROOT/lib/host-$host.sh"
  [ -f "$file" ] || die "unknown RELEASE_HOST '$host' (no $file)"
  # shellcheck source=/dev/null
  . "$file"
}

# 打印某个子命令文件头部的用法说明(从第 3 行起、到第一个非注释行为止)。
print_usage() {
  sed -n '3,/^[^#]/{/^#/s/^# \{0,1\}//p}' "$1"
}

# require_env LABEL VAR... :这些环境变量都非空返回 0;缺了就打一条通知并返回 1。
# 渠道发布命令用它实现"缺机密或变量就跳过,不让整个发布失败"。
require_env() {
  local label="$1"
  shift
  local v missing=()
  for v in "$@"; do
    [ -n "${!v-}" ] || missing+=("$v")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    notice "${missing[*]} is not set; skipping $label"
    return 1
  fi
}
