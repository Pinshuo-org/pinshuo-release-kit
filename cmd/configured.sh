#!/usr/bin/env bash
# Check that the secrets and variables a channel release needs are all configured
#
# Usage: release configured --label TEXT [--output FILE] VAR...
#
# VAR is an environment variable name. If all are non-empty, outputs enabled=true; otherwise prints a notice and outputs enabled=false. Both cases return 0, so later steps use enabled to decide whether to run, and missing configuration does not fail the whole release. Output is appended to --output (e.g. "$GITHUB_OUTPUT"); if --output is not given it is printed.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

label=""
out=""
vars=()
while [ $# -gt 0 ]; do
  case "$1" in
    --label) label="${2:?--label needs text}"; shift 2 ;;
    --output) out="${2:?--output needs a file}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    -*) die "configured: unknown option '$1'" ;;
    *) vars+=("$1"); shift ;;
  esac
done

[ -n "$label" ] && [ "${#vars[@]}" -gt 0 ] || die "configured: --label and at least one VAR are required"

if require_env "$label" "${vars[@]}"; then enabled=true; else enabled=false; fi
if [ -n "$out" ]; then echo "enabled=$enabled" >>"$out"; else echo "enabled=$enabled"; fi
