#!/usr/bin/env bash
# 给源码包签名,并用 dput 传到 Launchpad PPA
#
# 用法: release upload-ppa --ppa ppa:账号/名字 --key KEYID --dir DIR --source NAME [选项]
#
#   --ppa      目标 PPA,例如 ppa:owner/name。
#   --key      签名用的 GPG 密钥(要已经在当前的 GNUPGHOME 里)。这把密钥的指纹要先登记到 Launchpad 账号上,
#              而且账号要有这个 PPA 的上传权限;否则 Launchpad 会拒收或悄悄丢弃。
#   --dir      源码包的输出目录;其中每个 NAME_*_source.changes 各上传一次。
#   --source   源码包名(决定找哪些 .changes 文件)。
#   --passphrase-file  密钥有口令时的口令文件。
#   --dry-run  只签名并让 dput 模拟(--simulate),不真的上传。
# 需要:devscripts(debsign)、dput、gnupg。
#
# 上传之后 Launchpad 会发邮件(给密钥的邮箱)说收下或拒收;构建结果在 PPA 页面上。Launchpad 不收同名同版本的第二次上传:
# 要重传,把源码包的修订号加一,并沿用第一次的 orig。生成源码包不在本命令里,由产品自己的脚本完成。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

ppa=""
key=""
dir=""
source_name=""
passfile=""
dry=0
while [ $# -gt 0 ]; do
  case "$1" in
    --ppa) ppa="${2:?--ppa needs a target}"; shift 2 ;;
    --key) key="${2:?--key needs a key id}"; shift 2 ;;
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    --source) source_name="${2:?--source needs a package name}"; shift 2 ;;
    --passphrase-file) passfile="${2:?--passphrase-file needs a path}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "upload-ppa: unknown option '$1'" ;;
  esac
done
[[ "$ppa" =~ ^ppa:[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "upload-ppa: --ppa must look like ppa:owner/name, got '$ppa'"
[ -n "$key" ] && [ -d "$dir" ] && [ -n "$source_name" ] || die "upload-ppa: --key, --dir (an existing directory) and --source are required"
[[ "$source_name" =~ ^[A-Za-z0-9][A-Za-z0-9.+-]*$ ]] || die "upload-ppa: --source must be a Debian source package name, got '$source_name'"
for tool in debsign dput gpg; do
  command -v "$tool" >/dev/null || die "upload-ppa: $tool is required (apt install devscripts dput gnupg)"
done

shopt -s nullglob
changes=("$dir/${source_name}"_*_source.changes)
[ "${#changes[@]}" -gt 0 ] || die "upload-ppa: no ${source_name}_*_source.changes in $dir"

gpg_cmd=(gpg --batch --pinentry-mode loopback)
[ -z "$passfile" ] || gpg_cmd+=(--passphrase-file "$passfile")

for c in "${changes[@]}"; do
  echo "signing $(basename "$c")"
  # -S:只签源码包;--no-conf:不读用户的 devscripts 配置,结果不随机器变。
  debsign --no-conf -S -k"$key" -p"${gpg_cmd[*]}" "$c"
  if [ "$dry" = 1 ]; then
    dput --simulate "$ppa" "$c"
  else
    dput "$ppa" "$c"
  fi
done
