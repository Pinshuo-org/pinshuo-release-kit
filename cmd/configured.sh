#!/usr/bin/env bash
# 检查渠道发布需要的机密和变量是否都配置了
#
# 用法: release configured --label TEXT [--output FILE] VAR...
#
# VAR 是环境变量名。都非空就输出 enabled=true,否则打一条通知并输出 enabled=false;两种情况都返回 0,
# 后续步骤用 enabled 决定要不要跑,缺配置不让整个发布失败。输出写到 --output(追加,例如 "$GITHUB_OUTPUT"),不指定就打印。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

label=""
out=""
vars=()
while [ $# -gt 0 ]; do
  case "$1" in
    --label) label="${2:?--label needs text}"; shift 2 ;;
    --output) out="${2:?--output needs a file}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    -*) die "configured: unknown option '$1'" ;;
    *) vars+=("$1"); shift ;;
  esac
done

[ -n "$label" ] && [ "${#vars[@]}" -gt 0 ] || die "configured: --label and at least one VAR are required"

if require_env "$label" "${vars[@]}"; then enabled=true; else enabled=false; fi
if [ -n "$out" ]; then echo "enabled=$enabled" >>"$out"; else echo "enabled=$enabled"; fi
