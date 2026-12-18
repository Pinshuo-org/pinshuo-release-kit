#!/usr/bin/env bash
# Write the version variable marked in a script with the release version
#
# Usage: release stamp-version --file FILE --out FILE --version X.Y.Z [--var NAME] [--marker TEXT]
#
# Changes a line of the form  NAME="any value" # TEXT...  into  NAME="X.Y.Z" # TEXT..., everything else is kept as is.
# --var defaults to DEFAULT_VERSION, --marker defaults to release-stamp. After writing, the file is read back to check; fails if nothing was changed.
# The output file gets mode 0755. Only does the replacement; syntax checks and other product-specific checks stay with the caller.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

file=""
out=""
version=""
var="DEFAULT_VERSION"
marker="release-stamp"
while [ $# -gt 0 ]; do
  case "$1" in
    --file) file="${2:?--file needs a path}"; shift 2 ;;
    --out) out="${2:?--out needs a path}"; shift 2 ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --var) var="${2:?--var needs a name}"; shift 2 ;;
    --marker) marker="${2:?--marker needs text}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "stamp-version: unknown option '$1'" ;;
  esac
done

[ -n "$file" ] && [ -n "$out" ] && [ -n "$version" ] || die "stamp-version: --file, --out and --version are required"
[ -f "$file" ] || die "stamp-version: $file does not exist"
[[ "$version" =~ ^[0-9A-Za-z.+~-]+$ ]] || die "stamp-version: unsafe version '$version'"
[[ "$var" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "stamp-version: bad variable name '$var'"
[[ "$marker" =~ ^[A-Za-z0-9_.-]+$ ]] || die "stamp-version: bad marker '$marker'"

mkdir -p "$(dirname "$out")"
sed -E "s/^${var}=\"[^\"]*\"( # ${marker}.*)\$/${var}=\"${version}\"\1/" "$file" >"$out"
chmod 0755 "$out"

stamped=0
prefix="${var}=\"${version}\" # ${marker}"
while IFS= read -r line; do
  # shellcheck disable=SC2295
  if [[ "$line" == "$prefix"* ]]; then stamped=1; fi
done <"$out"
[ "$stamped" = 1 ] || die "$var was not stamped in $out"
