#!/usr/bin/env bash
# Build a signed APT repository from a set of .deb files (static files; any HTTP server works, e.g. GitHub Pages)
#
# Usage: release apt-repo --debs DIR --out DIR --key KEYID --pool NAME --origin NAME [options]
#
#   --debs DIR             Directory with the .deb files (put in every version: the repository is rebuilt in full each time, nothing from the last build is kept)
#   --out DIR              Output directory; must not exist or must be empty
#   --key KEYID            GPG key used for signing (must already be in the current GNUPGHOME)
#   --passphrase-file FILE Passphrase file, if the key has a passphrase
#   --pool NAME            Directory name under pool (pool/main/<initial>/NAME), usually the source package name
#   --origin NAME          Origin in Release (also the default for Label)
#   --label NAME           Label in Release; default: same as --origin
#   --description TEXT     Description in Release; default "<origin> packages"
#   --list-name NAME       File name under sources.list.d in the install instructions (NAME.list); default: --origin in lowercase
#   --keyring-name NAME    Public key file name (NAME.gpg and NAME.asc); default "<list-name>-archive-keyring"
#   --base-url URL         Repository URL; only used for the install instructions on the home page
#   --title TEXT           Home page title; default "<origin> APT repository"
#   --note TEXT            One-line note under the title (e.g. supported distributions)
#   --install LINE         Line added after "apt update" in the home page install instructions; repeatable; written as is
#
# Output:
#   pool/main/<initial>/NAME/*.deb
#   dists/stable/{Release,InRelease,Release.gpg}, dists/stable/main/binary-<arch>/{Packages,Packages.gz,Release}
#   <keyring-name>.gpg (binary public key, to put in /usr/share/keyrings/) and <keyring-name>.asc
#   index.html (install instructions), .nojekyll
# Requires: apt-utils (apt-ftparchive), gnupg.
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

# Escape & < > in text written into HTML. Uses sed: since bash 5.2 a & in a replacement string has a special meaning, so the behaviour differs by version.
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
  # Packages lists only this architecture's packages (packages for architecture all are listed in both).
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
# Stop GitHub Pages from running Jekyll (it ignores files whose names start with an underscore).
touch .nojekyll

echo "repository written to $out:"
find . -type f | sort
