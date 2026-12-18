#!/usr/bin/env bash
# Build container images from a manifest and push them (version and latest tags)
#
# Usage: release images build --manifest FILE --version X.Y.Z --registry PREFIX --source-url URL [--context DIR]
#       release images push  --manifest FILE --version X.Y.Z --registry PREFIX [--login-host HOST] [--no-latest]
#
# Each manifest line is "image | Containerfile path | license expression [| build args]"; lines starting with # and blank lines are ignored. The full image name is PREFIX/image:tag,
# e.g. PREFIX ghcr.io/pinshuo-org. The manifest order is the build and push order.
# The optional fourth column is space-separated KEY=VALUE, each becoming a --build-arg (for building different images from the same Containerfile, e.g. ENGINE=azure).
# build: builds each image with podman build, adding the labels org.opencontainers.image.{source,version,licenses}; the tag is X.Y.Z.
# push: if --login-host is given, logs in first with the environment variables REGISTRY_USER and REGISTRY_TOKEN (password on stdin);
#       then pushes X.Y.Z for each image, tags it latest and pushes latest. --no-latest pushes only X.Y.Z (for pre-releases and test releases, so the latest tag users rely on is untouched). Product-specific checks such as smoke tests are run by the caller between build and push.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$RELEASE_KIT_ROOT/lib/common.sh"

mode="${1-}"
case "$mode" in
  build | push) shift ;;
  -h | --help | "") print_usage "$0"; exit 0 ;;
  *) die "images: expected 'build' or 'push', got '$mode'" ;;
esac

manifest=""
version=""
registry=""
source_url=""
context="."
login_host=""
no_latest=0
while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) manifest="${2:?--manifest needs a file}"; shift 2 ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --registry) registry="${2:?--registry needs a value}"; shift 2 ;;
    --source-url) source_url="${2:?--source-url needs a value}"; shift 2 ;;
    --context) context="${2:?--context needs a directory}"; shift 2 ;;
    --login-host) login_host="${2:?--login-host needs a value}"; shift 2 ;;
    --no-latest) no_latest=1; shift ;;
    -h | --help) print_usage "$0"; exit 0 ;;
    *) die "images: unknown option '$1'" ;;
  esac
done

[ -n "$manifest" ] && [ -n "$version" ] && [ -n "$registry" ] || die "images: --manifest, --version and --registry are required"
[ -f "$manifest" ] || die "images: $manifest does not exist"
[[ "$version" =~ ^[0-9A-Za-z][0-9A-Za-z._-]*$ ]] || die "images: bad version '$version'"
[ "$mode" = push ] || [ -n "$source_url" ] || die "images build: --source-url is required"

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

# Read the manifest and fill the four arrays
names=()
files=()
licenses=()
buildargs=()
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in '' | '#'*) continue ;; esac
  IFS='|' read -r n f l a <<<"$line"
  names+=("$(trim "$n")")
  files+=("$(trim "$f")")
  licenses+=("$(trim "$l")")
  buildargs+=("$(trim "${a-}")")
done <"$manifest"
[ "${#names[@]}" -gt 0 ] || die "images: $manifest lists no images"

if [ "$mode" = build ]; then
  for i in "${!names[@]}"; do
    args=()
    for kv in ${buildargs[$i]}; do
      [[ "$kv" =~ ^[A-Za-z_][A-Za-z0-9_]*=.*$ ]] || die "images: bad build arg '$kv' for ${names[$i]} (expected KEY=VALUE)"
      args+=(--build-arg "$kv")
    done
    podman build -f "${files[$i]}" ${args[@]+"${args[@]}"} \
      --label "org.opencontainers.image.source=${source_url}" \
      --label "org.opencontainers.image.version=${version}" \
      --label "org.opencontainers.image.licenses=${licenses[$i]}" \
      -t "${registry}/${names[$i]}:${version}" "$context"
  done
  podman images
else
  if [ -n "$login_host" ]; then
    [ -n "${REGISTRY_USER-}" ] && [ -n "${REGISTRY_TOKEN-}" ] || die "images push: REGISTRY_USER and REGISTRY_TOKEN are required with --login-host"
    printf '%s' "$REGISTRY_TOKEN" | podman login "$login_host" -u "$REGISTRY_USER" --password-stdin
  fi
  for name in "${names[@]}"; do
    podman push "${registry}/${name}:${version}"
    [ "$no_latest" = 1 ] && continue
    podman tag "${registry}/${name}:${version}" "${registry}/${name}:latest"
    podman push "${registry}/${name}:latest"
  done
fi
