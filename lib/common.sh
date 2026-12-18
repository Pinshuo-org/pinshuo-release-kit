#!/usr/bin/env bash
# Functions shared by the subcommands. Load with source; do not run directly.
# Needs RELEASE_KIT_ROOT (set by bin/release).

# Under GitHub Actions, uses the annotation format; elsewhere plain text.
err() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::error::%s\n' "$*" >&2
  else
    printf 'error: %s\n' "$*" >&2
  fi
}

notice() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::notice::%s\n' "$*" >&2
  else
    printf 'notice: %s\n' "$*" >&2
  fi
}

die() {
  err "$*"
  exit 1
}

# Load the release platform adapter, which provides the host_* functions (see the header of lib/host-github.sh).
load_host() {
  local host="${RELEASE_HOST:-github}"
  local file="$RELEASE_KIT_ROOT/lib/host-$host.sh"
  [ -f "$file" ] || die "unknown RELEASE_HOST '$host' (no $file)"
  # shellcheck source=/dev/null
  . "$file"
}

# Print the usage text from the header of a subcommand file (from line 3 to the first non-comment line).
print_usage() {
  sed -n '3,/^[^#]/{/^#/s/^# \{0,1\}//p}' "$1"
}

# require_env LABEL VAR...: returns 0 if these environment variables are all non-empty; otherwise prints a notice and returns 1.
# Channel release commands use it to skip (instead of failing the whole release) when a secret or variable is missing.
require_env() {
  local label="$1"
  shift
  local v missing=()
  for v in "$@"; do
    [ -n "${!v-}" ] || missing+=("$v")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    notice "${missing[*]} is not set; skipping $label"
    return 1
  fi
}
