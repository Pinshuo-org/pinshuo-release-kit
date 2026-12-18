#!/usr/bin/env bash
# Check that the release's asset names are all present, and verify the downloaded files against SHA256SUMS
#
# Usage: release verify-assets --tag TAG --version X.Y.Z --expect FILE
#                             [--checksums NAME --download PATTERN... [--work DIR]]
#
# --expect points to the expected list, one "kind | description | pattern" per line; lines starting with # and blank lines are ignored:
#   literal | Windows installer | pinshuo-mini-{version}-windows-x86_64-setup.exe
#   regex   | fcitx5 RPM     | ^pinshuo-mini-fcitx5-{version_re}-[0-9]+[.]x86_64[.]rpm$
# In patterns, {version} is replaced by the version, and {version_re} by the version with dots turned into [.] (for regex).
# literal requires an asset name exactly equal to it; regex requires an asset name matching it (ERE). Each missing item is reported with its description, and the command fails at the end.
# With --checksums: also downloads the --download assets to --work (default a temporary directory) and runs sha256sum -c there.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

tag=""
version=""
expect=""
checksums=""
work=""
downloads=()
while [ $# -gt 0 ]; do
  case "$1" in
    --tag) tag="${2:?--tag needs a value}"; shift 2 ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --expect) expect="${2:?--expect needs a file}"; shift 2 ;;
    --checksums) checksums="${2:?--checksums needs a name}"; shift 2 ;;
    --download) downloads+=("${2:?--download needs a pattern}"); shift 2 ;;
    --work) work="${2:?--work needs a directory}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "verify-assets: unknown option '$1'" ;;
  esac
done

[ -n "$tag" ] && [ -n "$version" ] && [ -n "$expect" ] || die "verify-assets: --tag, --version and --expect are required"
[ -f "$expect" ] || die "verify-assets: $expect does not exist"

load_host
host_release_summary "$tag"
names="$(host_asset_names "$tag")"
echo "$names"

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

version_re="${version//./[.]}"
absent=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in '' | '#'*) continue ;; esac
  IFS='|' read -r kind label pattern <<<"$line"
  kind="$(trim "$kind")"
  label="$(trim "$label")"
  pattern="$(trim "$pattern")"
  pattern="${pattern//\{version_re\}/$version_re}"
  pattern="${pattern//\{version\}/$version}"
  case "$kind" in
    literal) grep -qxF -- "$pattern" <<<"$names" || { err "Release $tag is missing $label: $pattern"; absent=1; } ;;
    regex) grep -qE -- "$pattern" <<<"$names" || { err "Release $tag is missing $label (/$pattern/)"; absent=1; } ;;
    *) die "verify-assets: unknown kind '$kind' in $expect" ;;
  esac
done <"$expect"
[ "$absent" = 0 ] || exit 1

if [ -n "$checksums" ]; then
  [ "${#downloads[@]}" -gt 0 ] || die "verify-assets: --checksums needs at least one --download"
  work="${work:-$(mktemp -d)}"
  host_asset_download "$tag" "$work" "${downloads[@]}"
  (cd "$work" && sha256sum -c "$checksums")
fi
