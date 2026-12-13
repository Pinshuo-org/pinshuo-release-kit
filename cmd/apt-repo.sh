#!/usr/bin/env bash
# 用一批 .deb 生成已签名的 APT 仓库(静态文件,放在任何 HTTP 服务上都行,例如 GitHub Pages)
#
# 用法: release apt-repo --debs DIR --out DIR --key KEYID --pool NAME --origin NAME [选项]
#
#   --debs DIR             放 .deb 的目录(所有历史版本都放进来:仓库每次整体重建,不保留上一次的状态)
#   --out DIR              输出目录;必须不存在或为空
#   --key KEYID            用来签名的 GPG 密钥(要已经在当前的 GNUPGHOME 里)
#   --passphrase-file FILE 密钥有口令时的口令文件
#   --pool NAME            pool 下的目录名(pool/main/<首字母>/NAME),一般用源码包名
#   --origin NAME          Release 里的 Origin(也是 Label 的默认值)
#   --label NAME           Release 里的 Label,默认同 --origin
#   --description TEXT     Release 里的 Description,默认 "<origin> packages"
#   --list-name NAME       安装说明里 sources.list.d 下的文件名(NAME.list),默认 --origin 小写
#   --keyring-name NAME    公钥文件名(NAME.gpg 和 NAME.asc),默认 "<list-name>-archive-keyring"
#   --base-url URL         仓库的网址,只用来写首页上的安装说明
#   --title TEXT           首页标题,默认 "<origin> APT repository"
#   --note TEXT            首页标题下的一句说明(例如支持的发行版)
#   --install LINE         首页安装说明里 apt update 之后追加的一行,可重复;原样写入
#
# 产物:
#   pool/main/<首字母>/NAME/*.deb
#   dists/stable/{Release,InRelease,Release.gpg}、dists/stable/main/binary-<架构>/{Packages,Packages.gz,Release}
#   <keyring-name>.gpg(二进制公钥,放到 /usr/share/keyrings/)和 <keyring-name>.asc
#   index.html(安装说明)、.nojekyll
# 需要:apt-utils(apt-ftparchive)、gnupg。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

debs=""
out=""
key=""
passfile=""
pool=""
origin=""
label=""
description=""
list_name=""
keyring=""
base_url="https://example.invalid/apt"
title=""
note=""
installs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --debs) debs="${2:?--debs needs a directory}"; shift 2 ;;
    --out) out="${2:?--out needs a directory}"; shift 2 ;;
    --key) key="${2:?--key needs a key id}"; shift 2 ;;
    --passphrase-file) passfile="${2:?--passphrase-file needs a path}"; shift 2 ;;
    --pool) pool="${2:?--pool needs a name}"; shift 2 ;;
    --origin) origin="${2:?--origin needs a name}"; shift 2 ;;
    --label) label="${2:?--label needs a name}"; shift 2 ;;
    --description) description="${2:?--description needs text}"; shift 2 ;;
    --list-name) list_name="${2:?--list-name needs a name}"; shift 2 ;;
    --keyring-name) keyring="${2:?--keyring-name needs a name}"; shift 2 ;;
    --base-url) base_url="${2:?--base-url needs a URL}"; shift 2 ;;
    --title) title="${2:?--title needs text}"; shift 2 ;;
    --note) note="${2:?--note needs text}"; shift 2 ;;
    --install) installs+=("${2:?--install needs a line}"); shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "apt-repo: unknown option '$1'" ;;
  esac
done
[ -n "$debs" ] && [ -n "$out" ] && [ -n "$key" ] && [ -n "$pool" ] && [ -n "$origin" ] \
  || die "apt-repo: --debs, --out, --key, --pool and --origin are required"
[[ "$pool" =~ ^[A-Za-z0-9][A-Za-z0-9.+-]*$ ]] || die "apt-repo: --pool must be a Debian source package name, got '$pool'"
label="${label:-$origin}"
description="${description:-$origin packages}"
list_name="${list_name:-${origin,,}}"
keyring="${keyring:-$list_name-archive-keyring}"
title="${title:-$origin APT repository}"
[[ "$list_name" =~ ^[A-Za-z0-9._-]+$ ]] || die "apt-repo: --list-name has characters that are not allowed: '$list_name'"
[[ "$keyring" =~ ^[A-Za-z0-9._-]+$ ]] || die "apt-repo: --keyring-name has characters that are not allowed: '$keyring'"
command -v apt-ftparchive >/dev/null || die "apt-repo: apt-ftparchive not found (install apt-utils)"
[ -d "$debs" ] || die "apt-repo: $debs is not a directory"

shopt -s nullglob
files=("$debs"/*.deb)
[ "${#files[@]}" -gt 0 ] || die "apt-repo: no .deb in $debs"
if [ -e "$out" ] && [ -n "$(ls -A "$out")" ]; then die "apt-repo: $out is not empty"; fi

suite=stable
component=main
pooldir="pool/$component/${pool:0:1}/$pool"
mkdir -p "$out/$pooldir"
cp "${files[@]}" "$out/$pooldir/"

gpg_sign=(gpg --batch --yes --local-user "$key")
[ -z "$passfile" ] || gpg_sign+=(--pinentry-mode loopback --passphrase-file "$passfile")

# 写进 HTML 的文字转义 & < >。用 sed:bash 5.2 起替换串里的 & 有特殊含义,换版本行为不同。
html() {
  printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

cd "$out"
archs=()
for deb in "$pooldir"/*.deb; do archs+=("$(dpkg-deb -f "$deb" Architecture)"); done
mapfile -t archs < <(printf '%s\n' "${archs[@]}" | sort -u)

for arch in "${archs[@]}"; do
  dir="dists/$suite/$component/binary-$arch"
  mkdir -p "$dir"
  # Packages 只列这个架构的包(架构为 all 的包两边都列)。
  apt-ftparchive --arch "$arch" packages "$pooldir" >"$dir/Packages"
  gzip -9kf "$dir/Packages"
  cat >"$dir/Release" <<REL
Archive: $suite
Component: $component
Origin: $origin
Label: $label
Architecture: $arch
REL
done

apt-ftparchive \
  -o "APT::FTPArchive::Release::Origin=$origin" \
  -o "APT::FTPArchive::Release::Label=$label" \
  -o "APT::FTPArchive::Release::Suite=$suite" \
  -o "APT::FTPArchive::Release::Codename=$suite" \
  -o "APT::FTPArchive::Release::Architectures=${archs[*]}" \
  -o "APT::FTPArchive::Release::Components=$component" \
  -o "APT::FTPArchive::Release::Description=$description" \
  release "dists/$suite" >"dists/$suite/Release"

"${gpg_sign[@]}" --clearsign -o "dists/$suite/InRelease" "dists/$suite/Release"
"${gpg_sign[@]}" --detach-sign -o "dists/$suite/Release.gpg" "dists/$suite/Release"
gpg --batch --yes --export "$key" >"$keyring.gpg"
gpg --batch --yes --armor --export "$key" >"$keyring.asc"

{
  echo '<!doctype html>'
  echo '<meta charset="utf-8">'
  echo "<title>$(html "$title")</title>"
  echo "<h1>$(html "$title")</h1>"
  if [ -n "$note" ]; then echo "<p>$(html "$note")</p>"; fi
  echo '<pre>'
  html "curl -fsSL $base_url/$keyring.gpg | sudo tee /usr/share/keyrings/$keyring.gpg >/dev/null"
  echo
  html "echo \"deb [signed-by=/usr/share/keyrings/$keyring.gpg] $base_url $suite $component\" | sudo tee /etc/apt/sources.list.d/$list_name.list"
  echo
  echo 'sudo apt update'
  for line in "${installs[@]+"${installs[@]}"}"; do
    html "$line"
    echo
  done
  echo '</pre>'
} >index.html
# 不让 GitHub Pages 用 Jekyll 处理(它会忽略下划线开头的文件)。
touch .nojekyll

echo "repository written to $out:"
find . -type f | sort
