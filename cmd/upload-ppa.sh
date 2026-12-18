#!/usr/bin/env bash
# Sign a source package and upload it to a Launchpad PPA with dput
#
# Usage: release upload-ppa --ppa ppa:owner/name --key KEYID --dir DIR --source NAME [options]
#
#   --ppa      Target PPA, e.g. ppa:owner/name.
#   --key      GPG key used for signing (must already be in the current GNUPGHOME). Its fingerprint must first be registered on the Launchpad account,
#              and the account must have upload rights to this PPA; otherwise Launchpad rejects or silently discards the upload.
#   --dir      Output directory of the source package; each NAME_*_source.changes in it is uploaded once.
#   --source   Source package name (decides which .changes files are used).
#   --passphrase-file  Passphrase file, if the key has a passphrase.
#   --dry-run  Only sign, and have dput simulate (--simulate) instead of uploading.
# Requires: devscripts (debsign), dput, gnupg.
#
# After the upload, Launchpad emails the key's address to say whether it was accepted or rejected; build results are on the PPA page. Launchpad does not accept a second upload of the same name and version:
# to re-upload, increase the source package revision by one and keep the first orig. Generating the source package is not done by this command; the product's own script does it.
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
  # -S: sign the source package only; --no-conf: do not read the user's devscripts config, so the result does not depend on the machine.
  debsign --no-conf -S -k"$key" -p"${gpg_cmd[*]}" "$c"
  if [ "$dry" = 1 ]; then
    dput --simulate "$ppa" "$c"
  else
    dput "$ppa" "$c"
  fi
done
