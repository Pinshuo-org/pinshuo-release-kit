#!/usr/bin/env bash
# 逐个包调用产品自己的 AUR 发布脚本,并管理 SSH 私钥文件
#
# 用法: release publish-aur --script PATH --version X.Y.Z --package NAME...
#
# 环境变量:AUR_SSH_PRIVATE_KEY(AUR 账号的 SSH 私钥内容)。缺了就打通知并以 0 退出(跳过)。
# 把私钥写到临时文件(权限 600,结束后删除),对每个 NAME 运行:
#   PATH --package NAME --version X.Y.Z --ssh-key 私钥文件 --push
# 打包文件的生成、.SRCINFO、提交和推送都在产品脚本里;本命令只管密钥和循环。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

script=""
version=""
packages=()
while [ $# -gt 0 ]; do
  case "$1" in
    --script) script="${2:?--script needs a path}"; shift 2 ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --package) packages+=("${2:?--package needs a name}"); shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "publish-aur: unknown option '$1'" ;;
  esac
done
[ -n "$script" ] && [ -n "$version" ] && [ "${#packages[@]}" -gt 0 ] || die "publish-aur: --script, --version and at least one --package are required"
[ -x "$script" ] || die "publish-aur: $script is not executable"

require_env "the AUR update" AUR_SSH_PRIVATE_KEY || exit 0

key="$(umask 077; mktemp)"
trap 'rm -f "$key"' EXIT
printf '%s\n' "$AUR_SSH_PRIVATE_KEY" >"$key"
for pkg in "${packages[@]}"; do
  "$script" --package "$pkg" --version "$version" --ssh-key "$key" --push
done
