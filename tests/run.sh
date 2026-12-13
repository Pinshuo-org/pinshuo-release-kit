#!/usr/bin/env bash
# 本地测试:用假适配层(lib/host-fake.sh)跑每个子命令的成功和失败情形。不联网,不需要 gh。
# 用法: tests/run.sh
# shellcheck disable=SC2015  # ok/bad 不会失败,A && ok || bad 是有意的写法
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
release="$here/../bin/release"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export RELEASE_HOST=fake
export FAKE_RELEASES="$tmp/releases"
mkdir -p "$FAKE_RELEASES"

pass=0
fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

# expect_ok NAME CMD... / expect_fail NAME CMD...(失败时的输出放到 $tmp/out)
expect_ok() {
  local name="$1"; shift
  if "$@" >"$tmp/out" 2>&1; then ok "$name"; else bad "$name"; sed 's/^/     /' "$tmp/out"; fi
}
expect_fail() {
  local name="$1"; shift
  if "$@" >"$tmp/out" 2>&1; then bad "$name (should have failed)"; else ok "$name"; fi
}
expect_out() { # NAME TEXT:上一条命令的输出里要有 TEXT
  if grep -qF -- "$2" "$tmp/out"; then ok "$1"; else bad "$1 (missing: $2)"; sed 's/^/     /' "$tmp/out"; fi
}

# ---- meta ----
mkdir -p "$FAKE_RELEASES/v1.2.3"
expect_ok "meta: existing release" "$release" meta --tag v1.2.3 --output "$tmp/meta.out"
if grep -qx 'version=1.2.3' "$tmp/meta.out" && grep -qx 'ref=refs/tags/v1.2.3' "$tmp/meta.out" && grep -qx 'tag=v1.2.3' "$tmp/meta.out"; then ok "meta: outputs"; else bad "meta: outputs"; fi
expect_fail "meta: pre-release tag rejected" "$release" meta --tag v1.2.3-rc1
expect_fail "meta: missing release rejected" "$release" meta --tag v9.9.9
(cd "$tmp" && git init -q repo && cd repo && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m x)
(cd "$tmp/repo" && env -u GITHUB_SHA "$release" meta >"$tmp/out" 2>&1)
grep -qx 'version=0.0.0-dev' "$tmp/out" && grep -qx 'tag=' "$tmp/out" && grep -q '^ref=[0-9a-f]\{40\}$' "$tmp/out" \
  && ok "meta: no tag builds only" || { bad "meta: no tag builds only"; cat "$tmp/out"; }

# ---- collect-assets ----
mkdir -p "$tmp/dist"
echo a >"$tmp/dist/pkg-1.0.rpm"
echo b >"$tmp/dist/pkg-debuginfo-1.0.rpm"
expect_ok "collect: exactly one" "$release" collect-assets --dest "$tmp/out1" --label RPM "$tmp/dist/pkg-[0-9]*.rpm"
[ -f "$tmp/out1/pkg-1.0.rpm" ] && ok "collect: copied" || bad "collect: copied"
expect_fail "collect: two matches fail" "$release" collect-assets --dest "$tmp/out2" --label RPM "$tmp/dist/*.rpm"
expect_out "collect: message names the label" "Expected exactly one RPM, found 2"
expect_fail "collect: no match fails" "$release" collect-assets --dest "$tmp/out3" "$tmp/dist/*.deb"
expect_ok "collect: rename" "$release" collect-assets --dest "$tmp/out4" --rename setup-1.0.exe "$tmp/dist/pkg-[0-9]*.rpm"
[ -f "$tmp/out4/setup-1.0.exe" ] && ok "collect: renamed" || bad "collect: renamed"
expect_fail "collect: rename with slash rejected" "$release" collect-assets --dest "$tmp/out5" --rename a/b "$tmp/dist/pkg-[0-9]*.rpm"

# ---- stamp-version ----
cat >"$tmp/script.sh" <<'EOF'
#!/bin/sh
DEFAULT_VERSION="latest" # release-stamp: replaced at release time
OTHER="latest"
echo hi
EOF
expect_ok "stamp: replaces marked line" "$release" stamp-version --file "$tmp/script.sh" --out "$tmp/stamped.sh" --version 1.2.3
grep -qx 'DEFAULT_VERSION="1.2.3" # release-stamp: replaced at release time' "$tmp/stamped.sh" && grep -qx 'OTHER="latest"' "$tmp/stamped.sh" \
  && ok "stamp: only the marked line changed" || bad "stamp: only the marked line changed"
[ -x "$tmp/stamped.sh" ] && ok "stamp: executable" || bad "stamp: executable"
printf 'DEFAULT_VERSION="latest"\n' >"$tmp/nomarker.sh"
expect_fail "stamp: no marker fails" "$release" stamp-version --file "$tmp/nomarker.sh" --out "$tmp/x.sh" --version 1.2.3
expect_fail "stamp: unsafe version rejected" "$release" stamp-version --file "$tmp/script.sh" --out "$tmp/x.sh" --version '1/2'

# ---- checksums ----
mkdir -p "$tmp/assets"
echo exe >"$tmp/assets/a-setup.exe"; echo rpm >"$tmp/assets/b.rpm"; echo sh >"$tmp/assets/run.sh"
expect_ok "checksums: writes list" "$release" checksums --dir "$tmp/assets" '*.exe' '*.rpm' run.sh
(cd "$tmp/assets" && sha256sum -c SHA256SUMS >/dev/null 2>&1) && ok "checksums: list verifies" || bad "checksums: list verifies"
[ "$(wc -l <"$tmp/assets/SHA256SUMS")" = 3 ] && ok "checksums: three entries" || bad "checksums: three entries"
expect_fail "checksums: unmatched pattern fails" "$release" checksums --dir "$tmp/assets" --out OTHER '*.deb'

# ---- verify-assets / upload-assets ----
cat >"$tmp/expect.txt" <<'EOF'
# demo
literal | installer | demo-{version}-setup.exe
literal | checksums | SHA256SUMS
regex   | rpm       | ^demo-{version_re}-[0-9]+[.]x86_64[.]rpm$
regex   | quoted    | ^demo-{version_re}-(setup|x)[.]exe$|["']
EOF
mkdir -p "$tmp/rel"
echo e >"$tmp/rel/demo-1.2.3-setup.exe"; echo r >"$tmp/rel/demo-1.2.3-1.x86_64.rpm"
(cd "$tmp/rel" && sha256sum demo-1.2.3-setup.exe demo-1.2.3-1.x86_64.rpm >SHA256SUMS)
expect_ok "upload: files reach the release" "$release" upload-assets --tag v1.2.3 --dir "$tmp/rel"
expect_ok "verify: all present, checksums match" "$release" verify-assets --tag v1.2.3 --version 1.2.3 --expect "$tmp/expect.txt" \
  --checksums SHA256SUMS --download '*.exe' --download '*.rpm' --download SHA256SUMS --work "$tmp/dl"
expect_fail "verify: other version is missing" "$release" verify-assets --tag v1.2.3 --version 1.2.4 --expect "$tmp/expect.txt"
expect_out "verify: message names the missing item" "missing installer: demo-1.2.4-setup.exe"
echo tampered >"$FAKE_RELEASES/v1.2.3/demo-1.2.3-setup.exe"
expect_fail "verify: tampered asset fails checksum" "$release" verify-assets --tag v1.2.3 --version 1.2.3 --expect "$tmp/expect.txt" \
  --checksums SHA256SUMS --download '*.exe' --download '*.rpm' --download SHA256SUMS --work "$tmp/dl2"
expect_fail "upload: empty dir fails" "$release" upload-assets --tag v1.2.3 --dir "$tmp/empty"

# ---- entry ----
expect_ok "entry: help lists subcommands" "$release" help
expect_out "entry: help mentions meta" "meta"
expect_fail "entry: unknown subcommand" "$release" nope

echo
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
