#!/usr/bin/env bash
# 核对发布上的资产名都在,并校验下载文件的 SHA256SUMS
#
# 用法: release verify-assets --tag TAG --version X.Y.Z --expect FILE
#                             [--checksums NAME --download PATTERN... [--work DIR]]
#
# --expect 指向期望清单,每行 "种类 | 说明 | 模式",# 开头和空行忽略:
#   literal | Windows 安装器 | pinshuo-mini-{version}-windows-x86_64-setup.exe
#   regex   | fcitx5 RPM     | ^pinshuo-mini-fcitx5-{version_re}-[0-9]+[.]x86_64[.]rpm$
# 模式里 {version} 换成版本号,{version_re} 换成把点转成 [.] 的版本号(给 regex 用)。
# literal 要求有一个资产名与之完全相同,regex 要求有一个资产名匹配(ERE)。缺哪条就报哪条的说明,最后统一失败。
# 给了 --checksums:再把 --download 指定的资产下载到 --work(默认临时目录),在那里运行 sha256sum -c。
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
missing=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in '' | '#'*) continue ;; esac
  IFS='|' read -r kind label pattern <<<"$line"
  kind="$(trim "$kind")"
  label="$(trim "$label")"
  pattern="$(trim "$pattern")"
  pattern="${pattern//\{version_re\}/$version_re}"
  pattern="${pattern//\{version\}/$version}"
  case "$kind" in
    literal) grep -qxF -- "$pattern" <<<"$names" || { err "Release $tag is missing $label: $pattern"; missing=1; } ;;
    regex) grep -qE -- "$pattern" <<<"$names" || { err "Release $tag is missing $label (/$pattern/)"; missing=1; } ;;
    *) die "verify-assets: unknown kind '$kind' in $expect" ;;
  esac
done <"$expect"
[ "$missing" = 0 ] || exit 1

if [ -n "$checksums" ]; then
  [ "${#downloads[@]}" -gt 0 ] || die "verify-assets: --checksums needs at least one --download"
  work="${work:-$(mktemp -d)}"
  host_asset_download "$tag" "$work" "${downloads[@]}"
  (cd "$work" && sha256sum -c "$checksums")
fi
