#!/usr/bin/env bash
# Push a new PKGBUILD version to AUR packages (version and checksum written into a copy; .SRCINFO generated in an Arch container)
#
# Usage: release publish-aur --version X.Y.Z --source-url URL --package AUR_NAME=PKGBUILD_PATH... [options]
#
#   --version X.Y.Z      Version to publish (the version of the tag)
#   --source-url URL     Source package URL; {version} is replaced by the version; all packages share this one source
#   --package NAME=FILE  AUR package name and the PKGBUILD path in the repository; repeatable
#   --tarball FILE       Compute the checksum from this file instead of downloading (for local trials)
#   --work DIR          Work directory, default ./release-aur; emptied on each run
#   --image IMAGE       Container image used to generate .SRCINFO; default docker.io/library/archlinux:latest
#   --git-name NAME     Committer name when pushing to AUR (required for pushing)
#   --git-email EMAIL   Committer email when pushing to AUR (required for pushing)
#   --aur-url URL       AUR SSH URL prefix; default ssh://aur@aur.archlinux.org (for testing)
#   --dry-run           Only generate PKGBUILD and .SRCINFO in the work directory; push nothing and do not need the key
#
# Environment: AUR_SSH_PRIVATE_KEY (the SSH private key of the AUR account). Without --dry-run, if it is missing, prints a notice and exits 0 (skipped).
# The key is written to a temporary file (mode 600, deleted afterwards). pkgver, pkgrel (set to 1) and sha256sums in the PKGBUILD are replaced; the repository's files are untouched.
# No commit if nothing changed (PKGBUILD and .SRCINFO the same as on AUR). Needs podman, curl and git; pushing also needs ssh.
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

# Files chowned inside the container last time map to a sub-uid on the host, so a plain rm cannot delete them.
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
