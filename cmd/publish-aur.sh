#!/usr/bin/env bash
# 把 PKGBUILD 的新版本推到 AUR 包(版本和校验和写进副本,.SRCINFO 在 Arch 容器里生成)
#
# 用法: release publish-aur --version X.Y.Z --source-url URL --package AUR包名=PKGBUILD路径... [选项]
#
#   --version X.Y.Z      发布的版本(标签对应的版本号)
#   --source-url URL     源码包地址,其中的 {version} 换成版本号;所有包共用这一份源码
#   --package NAME=FILE  AUR 包名和仓库里的 PKGBUILD 路径,可重复
#   --tarball FILE       用这个文件算校验和,不下载(本地试用)
#   --work DIR           工作目录,默认 ./release-aur;每次先清空
#   --image IMAGE        生成 .SRCINFO 用的容器镜像,默认 docker.io/library/archlinux:latest
#   --git-name NAME      推送到 AUR 时的提交者名字(推送必填)
#   --git-email EMAIL    推送到 AUR 时的提交者邮箱(推送必填)
#   --aur-url URL        AUR 的 SSH 地址前缀,默认 ssh://aur@aur.archlinux.org(测试用)
#   --dry-run            只在工作目录里生成 PKGBUILD 和 .SRCINFO,什么都不推,也不需要私钥
#
# 环境变量:AUR_SSH_PRIVATE_KEY(AUR 账号的 SSH 私钥内容)。不带 --dry-run 时缺了就打通知并以 0 退出(跳过)。
# 私钥写到临时文件(权限 600,结束后删除)。PKGBUILD 里的 pkgver、pkgrel(置 1)、sha256sums 被替换;仓库里的文件不动。
# 没有改动(PKGBUILD 和 .SRCINFO 与 AUR 上一样)时不提交。需要 podman、curl、git;推送还需要 ssh。
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

version=""
source_url=""
tarball=""
work="release-aur"
image="docker.io/library/archlinux:latest"
git_name=""
git_email=""
aur_url="ssh://aur@aur.archlinux.org"
dry=0
names=()
files=()
while [ $# -gt 0 ]; do
  case "$1" in
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --source-url) source_url="${2:?--source-url needs a URL}"; shift 2 ;;
    --package)
      spec="${2:?--package needs NAME=FILE}"
      [[ "$spec" == ?*=?* ]] || die "publish-aur: --package must look like NAME=FILE, got '$spec'"
      names+=("${spec%%=*}")
      files+=("${spec#*=}")
      shift 2
      ;;
    --tarball) tarball="${2:?--tarball needs a path}"; shift 2 ;;
    --work) work="${2:?--work needs a directory}"; shift 2 ;;
    --image) image="${2:?--image needs a name}"; shift 2 ;;
    --git-name) git_name="${2:?--git-name needs a value}"; shift 2 ;;
    --git-email) git_email="${2:?--git-email needs a value}"; shift 2 ;;
    --aur-url) aur_url="${2:?--aur-url needs a URL}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "publish-aur: unknown option '$1'" ;;
  esac
done
[ -n "$version" ] && [ "${#names[@]}" -gt 0 ] || die "publish-aur: --version and at least one --package are required"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "publish-aur: --version must be X.Y.Z, got '$version'"
[ -n "$source_url" ] || [ -n "$tarball" ] || die "publish-aur: --source-url (or --tarball) is required"
[[ "$work" != "" && "$work" != "/" && "$work" != "." ]] || die "publish-aur: --work must be a dedicated directory, got '$work'"
for f in "${files[@]}"; do [ -f "$f" ] || die "publish-aur: PKGBUILD $f does not exist"; done

if [ "$dry" = 0 ]; then
  require_env "the AUR update" AUR_SSH_PRIVATE_KEY || exit 0
  [ -n "$git_name" ] && [ -n "$git_email" ] || die "publish-aur: pushing needs --git-name and --git-email"
fi

# 上一次容器里 chown 过的文件在宿主上是子 uid,普通 rm 删不掉。
rm -rf "$work" 2>/dev/null || podman unshare rm -rf "$work"
mkdir -p "$work"
work="$(cd "$work" && pwd)"

if [ -z "$tarball" ]; then
  tarball="$work/source.tar.gz"
  curl -fsSL -o "$tarball" "${source_url//\{version\}/$version}"
fi
sum="$(sha256sum "$tarball" | awk '{print $1}')"

key=""
if [ "$dry" = 0 ]; then
  key="$(umask 077; mktemp)"
  trap 'rm -f "$key"' EXIT
  printf '%s\n' "$AUR_SSH_PRIVATE_KEY" >"$key"
fi

for i in "${!names[@]}"; do
  pkg="${names[$i]}"
  out="$work/$pkg"
  mkdir -p "$out"
  sed -E "s/^pkgver=.*/pkgver=$version/; s/^pkgrel=.*/pkgrel=1/; s/^sha256sums=.*/sha256sums=('$sum')/" "${files[$i]}" >"$out/PKGBUILD"
  grep -q "^sha256sums=('$sum')" "$out/PKGBUILD" || die "publish-aur: could not write the checksum into $pkg's PKGBUILD"

  podman run --rm --network=none --security-opt label=disable -v "$out:/pkg" "$image" bash -euc '
    useradd -m builder
    chown -R builder /pkg
    cd /pkg
    su builder -c "makepkg --printsrcinfo" >/pkg/.SRCINFO
  '
  echo "--- $pkg .SRCINFO"
  cat "$out/.SRCINFO"
  if [ "$dry" = 1 ]; then
    echo "dry run: nothing pushed (files in $out)"
    continue
  fi

  clone="$(mktemp -d)"
  (
    export GIT_SSH_COMMAND="ssh -i $key -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
    git clone "$aur_url/$pkg.git" "$clone/aur"
    cp "$out/PKGBUILD" "$out/.SRCINFO" "$clone/aur/"
    cd "$clone/aur"
    git add PKGBUILD .SRCINFO
    if git diff --cached --quiet; then
      echo "AUR package $pkg is already up to date"
      exit 0
    fi
    git -c user.name="$git_name" -c user.email="$git_email" commit -q -m "Update to $version"
    git push origin HEAD:master
  ) || { rm -rf "$clone"; die "publish-aur: updating $pkg failed"; }
  rm -rf "$clone"
done
