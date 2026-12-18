#!/usr/bin/env bash
# Have Fedora COPR build the RPM from the tag, and wait for the result
#
# Usage: release publish-copr --clone-url URL --commit REF --spec PATH
#
# Environment: COPR_CONFIG (the content of the copr-cli config file) and COPR_PROJECT (owner/project). If either is missing, prints a notice and exits 0 (skipped).
# Writes the config to ~/.config/copr (mode 600), installs copr-cli with pipx, then submits a git-based build: COPR clones the URL,
# builds a source RPM at REF with the repository's .copr/Makefile (make_srpm), then builds from the PATH spec. If the build fails, this command fails.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

clone_url=""
commit=""
spec=""
while [ $# -gt 0 ]; do
  case "$1" in
    --clone-url) clone_url="${2:?--clone-url needs a value}"; shift 2 ;;
    --commit) commit="${2:?--commit needs a value}"; shift 2 ;;
    --spec) spec="${2:?--spec needs a path}"; shift 2 ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "publish-copr: unknown option '$1'" ;;
  esac
done
[ -n "$clone_url" ] && [ -n "$commit" ] && [ -n "$spec" ] || die "publish-copr: --clone-url, --commit and --spec are required"

require_env "the COPR build" COPR_CONFIG COPR_PROJECT || exit 0

mkdir -p "$HOME/.config"
(umask 077; printf '%s\n' "$COPR_CONFIG" >"$HOME/.config/copr")
pipx install copr-cli >/dev/null
copr-cli buildscm --clone-url "$clone_url" --commit "$commit" \
  --type git --method make_srpm --spec "$spec" "$COPR_PROJECT"
