#!/usr/bin/env bash
# Import the GPG private key in an environment variable into a new keyring, and write the variables needed for signing
#
# Usage: release gpg-import --key-env VAR [--pass-env VAR] --home DIR --env-file FILE
#
# --key-env   Name of the environment variable holding the ASCII private key (e.g. APT_GPG_PRIVATE_KEY).
# --pass-env  Name of the environment variable holding the passphrase; optional. An empty variable means the key has no passphrase.
# --home      New keyring directory (mode 700), used later as GNUPGHOME.
# --env-file  Writes a file that can be sourced, defining GNUPGHOME, GPG_KEY (fingerprint of the first private key),
#             GPG_PASSPHRASE_FILE (passphrase file path if there is a passphrase, mode 600; otherwise empty).
# The private key and passphrase are never printed.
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
