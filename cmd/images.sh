#!/usr/bin/env bash
# 按清单构建容器镜像并推送(版本号和 latest 两个标签)
#
# 用法: release images build --manifest FILE --version X.Y.Z --registry PREFIX --source-url URL [--context DIR]
#       release images push  --manifest FILE --version X.Y.Z --registry PREFIX [--login-host HOST] [--no-latest]
#
# 清单每行 "镜像名 | Containerfile 路径 | 许可证表达式 [| 构建参数]",# 开头和空行忽略。镜像的完整名字是 PREFIX/镜像名:标签,
# 例如 PREFIX 为 ghcr.io/pinshuo-org。清单的顺序就是构建和推送的顺序。
# 第四列可选:空格分隔的 KEY=VALUE,每个变成一个 --build-arg(同一个 Containerfile 按参数构建出不同的镜像时用,例如 ENGINE=azure)。
# build:每个镜像用 podman build,加 org.opencontainers.image.{source,version,licenses} 三个标签,标签是 X.Y.Z。
# push:给了 --login-host 时,先用环境变量 REGISTRY_USER 和 REGISTRY_TOKEN 登录(口令走标准输入);
#       再对每个镜像推 X.Y.Z,打上 latest 再推 latest。--no-latest 只推 X.Y.Z(预发布和测试发布用,不动用户在用的 latest)。冒烟测试等产品相关的检查在 build 和 push 之间由调用方做。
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

# 读清单,填充三个数组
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
