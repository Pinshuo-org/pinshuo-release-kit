#!/usr/bin/env bash
# 把环境变量里的 GPG 私钥导入一个新的钥匙环,并写出签名要用的变量
#
# 用法: release gpg-import --key-env VAR [--pass-env VAR] --home DIR --env-file FILE
#
# --key-env   存放 ASCII 私钥的环境变量名(例如 APT_GPG_PRIVATE_KEY)。
# --pass-env  存放口令的环境变量名,可以不给;变量为空表示密钥没有口令。
# --home      新钥匙环目录(权限 700),稍后作为 GNUPGHOME 使用。
# --env-file  写出一个可以 source 的文件,定义 GNUPGHOME、GPG_KEY(第一把私钥的指纹)、
#             GPG_PASSPHRASE_FILE(有口令时是口令文件路径,权限 600,否则为空)。
# 私钥和口令不会打印出来。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

key_env=""
pass_env=""
home=""
env_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --key-env) key_env="${2:?--key-env needs a name}"; shift 2 ;;
    --pass-env) pass_env="${2:?--pass-env needs a name}"; shift 2 ;;
    --home) home="${2:?--home needs a directory}"; shift 2 ;;
    --env-file) env_file="${2:?--env-file needs a path}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "gpg-import: unknown option '$1'" ;;
  esac
done

[ -n "$key_env" ] && [ -n "$home" ] && [ -n "$env_file" ] || die "gpg-import: --key-env, --home and --env-file are required"
[[ "$key_env" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "gpg-import: bad variable name '$key_env'"
[ -z "$pass_env" ] || [[ "$pass_env" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "gpg-import: bad variable name '$pass_env'"
[ -n "${!key_env-}" ] || die "gpg-import: $key_env is empty"

install -d -m 700 "$home"
export GNUPGHOME="$home"
printf '%s' "${!key_env}" | gpg --batch --quiet --import
fpr="$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')"
[ -n "$fpr" ] || die "gpg-import: no secret key after import"

passfile=""
if [ -n "$pass_env" ] && [ -n "${!pass_env-}" ]; then
  passfile="$home/passphrase"
  (umask 077; printf '%s' "${!pass_env}" >"$passfile")
fi

(umask 077; printf 'export GNUPGHOME=%q\nexport GPG_KEY=%q\nexport GPG_PASSPHRASE_FILE=%q\n' "$home" "$fpr" "$passfile" >"$env_file")
echo "imported key $fpr"
