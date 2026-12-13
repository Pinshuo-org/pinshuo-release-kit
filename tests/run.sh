#!/usr/bin/env bash
# 本地测试:用假适配层(lib/host-fake.sh)跑每个子命令的成功和失败情形。不联网,不需要 gh。
# 用法: tests/run.sh
# shellcheck disable=SC2015,SC1091,SC2012  # ok/bad 不会失败;动态 source 和 ls 在测试里无害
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

# ---- stage 3: channel helpers (假工具放在 $tmp/bin,调用记录在 $tmp/calls) ----
mkdir -p "$tmp/bin"
calls="$tmp/calls"
for tool in pipx copr-cli; do
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\n' "$tool" "$calls" >"$tmp/bin/$tool"
done
cat >"$tmp/bin/podman" <<PODMAN
#!/usr/bin/env bash
echo "podman \$*" >>"$calls"
if [[ "\$*" == *--password-stdin* ]]; then echo "stdin=\$(cat)" >>"$calls"; fi
PODMAN
chmod +x "$tmp"/bin/*
withstubs() { PATH="$tmp/bin:$PATH" "$@"; }

# configured
out="$("$release" configured --label "demo channel" A_UNSET_VAR 2>/dev/null)"
[ "$out" = "enabled=false" ] && ok "configured: missing var disables" || bad "configured: missing var disables"
out="$(A_SET=1 B_SET=2 "$release" configured --label "demo channel" A_SET B_SET 2>/dev/null)"
[ "$out" = "enabled=true" ] && ok "configured: all set enables" || bad "configured: all set enables"
expect_ok "configured: missing var still exits 0" "$release" configured --label "demo channel" A_UNSET_VAR
expect_out "configured: notice names the variable" "A_UNSET_VAR is not set; skipping demo channel"

# publish-copr
: >"$calls"
expect_ok "copr: unset config is skipped" env -u COPR_CONFIG -u COPR_PROJECT "$release" publish-copr --clone-url https://x/y.git --commit v1.2.3 --spec p.spec
[ ! -s "$calls" ] && ok "copr: nothing ran when skipped" || bad "copr: nothing ran when skipped"
expect_ok "copr: submits the build" env HOME="$tmp/home" COPR_CONFIG="[copr-cli]
login = abc" COPR_PROJECT=owner/proj PATH="$tmp/bin:$PATH" "$release" publish-copr --clone-url https://x/y.git --commit v1.2.3 --spec p.spec
grep -qx 'copr-cli buildscm --clone-url https://x/y.git --commit v1.2.3 --type git --method make_srpm --spec p.spec owner/proj' "$calls" && ok "copr: copr-cli arguments" || { bad "copr: copr-cli arguments"; cat "$calls"; }
[ "$(stat -c %a "$tmp/home/.config/copr")" = 600 ] && grep -q '^login = abc' "$tmp/home/.config/copr" && ok "copr: config written with mode 600" || bad "copr: config written with mode 600"

# publish-aur
cat >"$tmp/aur.sh" <<AURSCRIPT
#!/usr/bin/env bash
key=""; for ((i=1;i<=\$#;i++)); do [ "\${!i}" = --ssh-key ] && { j=\$((i+1)); key=\${!j}; }; done
echo "aur \$* keycontent=\$(cat "\$key") mode=\$(stat -c %a "\$key")" >>"$calls"
echo "\$key" >"$tmp/aur.keypath"
AURSCRIPT
chmod +x "$tmp/aur.sh"
: >"$calls"
expect_ok "aur: unset key is skipped" env -u AUR_SSH_PRIVATE_KEY "$release" publish-aur --script "$tmp/aur.sh" --version 1.2.3 --package fcitx5
[ ! -s "$calls" ] && ok "aur: nothing ran when skipped" || bad "aur: nothing ran when skipped"
expect_ok "aur: runs each package" env AUR_SSH_PRIVATE_KEY=SECRETKEY "$release" publish-aur --script "$tmp/aur.sh" --version 1.2.3 --package fcitx5 --package ibus
[ "$(grep -c '^aur ' "$calls")" = 2 ] && grep -q -- '--package ibus --version 1.2.3 --ssh-key .* --push keycontent=SECRETKEY mode=600' "$calls" && ok "aur: arguments, key content and mode" || { bad "aur: arguments, key content and mode"; cat "$calls"; }
[ ! -e "$(cat "$tmp/aur.keypath")" ] && ok "aur: key file removed afterwards" || bad "aur: key file removed afterwards"

# gpg-import(需要本机有 gpg)
if command -v gpg >/dev/null; then
  gh1="$(mktemp -d)"
  chmod 700 "$gh1"
  GNUPGHOME="$gh1" gpg --batch --quiet --passphrase '' --quick-generate-key "kit-test@example.invalid" default default never 2>/dev/null
  armored="$(GNUPGHOME="$gh1" gpg --batch --armor --export-secret-keys)"
  want="$(GNUPGHOME="$gh1" gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')"
  gh2="$tmp/gnupg-new"
  expect_ok "gpg-import: imports the key" env KEY_VAR="$armored" PASS_VAR=hunter2 "$release" gpg-import --key-env KEY_VAR --pass-env PASS_VAR --home "$gh2" --env-file "$tmp/gpg.env"
  got_key="$(. "$tmp/gpg.env"; echo "$GPG_KEY")"
  got_home="$(. "$tmp/gpg.env"; echo "$GNUPGHOME")"
  got_pass="$(. "$tmp/gpg.env"; echo "$GPG_PASSPHRASE_FILE")"
  [ "$got_key" = "$want" ] && [ "$got_home" = "$gh2" ] && ok "gpg-import: env file has home and fingerprint" || bad "gpg-import: env file has home and fingerprint"
  [ "$(stat -c %a "$got_pass")" = 600 ] && [ "$(cat "$got_pass")" = hunter2 ] && ok "gpg-import: passphrase file mode 600" || bad "gpg-import: passphrase file mode 600"
  expect_ok "gpg-import: no passphrase gives empty path" env KEY_VAR="$armored" "$release" gpg-import --key-env KEY_VAR --home "$tmp/gnupg-nopass" --env-file "$tmp/gpg2.env"
  [ -z "$(. "$tmp/gpg2.env"; echo "$GPG_PASSPHRASE_FILE")" ] && ok "gpg-import: empty passphrase path" || bad "gpg-import: empty passphrase path"
  expect_fail "gpg-import: empty key variable fails" env KEY_VAR= "$release" gpg-import --key-env KEY_VAR --home "$tmp/gnupg-x" --env-file "$tmp/gpg3.env"
  rm -rf "$gh1"
else
  echo "skip gpg-import tests (no gpg)"
fi

# fetch-assets 和 upload-assets --file
export FAKE_RELEASES="$tmp/releases3"
mkdir -p "$FAKE_RELEASES"/{v1.0.0,v1.1.0,v1.2.0,v2.0.0,v3.0.0-rc1}
echo a >"$FAKE_RELEASES/v1.0.0/p_1.0.0_amd64.deb"
echo b >"$FAKE_RELEASES/v1.1.0/p_1.1.0_amd64.deb"
echo c >"$FAKE_RELEASES/v2.0.0/p_2.0.0_amd64.deb"
touch "$FAKE_RELEASES/v2.0.0/.draft"
echo d >"$FAKE_RELEASES/v3.0.0-rc1/p_3.0.0_amd64.deb"
touch "$FAKE_RELEASES/v3.0.0-rc1/.prerelease"
echo x >"$FAKE_RELEASES/v1.2.0/readme.txt"
expect_ok "fetch: all published" "$release" fetch-assets --dir "$tmp/debs" --pattern 'p_*.deb' --all-published
[ "$(ls "$tmp/debs" | sort | tr '\n' ' ')" = "p_1.0.0_amd64.deb p_1.1.0_amd64.deb " ] && ok "fetch: drafts and pre-releases excluded" || { bad "fetch: drafts and pre-releases excluded"; ls "$tmp/debs"; }
expect_ok "fetch: one tag, nothing matching is fine" "$release" fetch-assets --dir "$tmp/one" --pattern 'zzz*' --tag v1.2.0
expect_fail "fetch: needs --tag or --all-published" "$release" fetch-assets --dir "$tmp/two" --pattern 'p_*.deb'
echo orig >"$tmp/orig.tar.xz"
expect_ok "upload: single file" "$release" upload-assets --tag v1.2.0 --file "$tmp/orig.tar.xz"
[ -f "$FAKE_RELEASES/v1.2.0/orig.tar.xz" ] && ok "upload: single file arrived" || bad "upload: single file arrived"
expect_fail "upload: missing file fails" "$release" upload-assets --tag v1.2.0 --file "$tmp/nope"

# images
cat >"$tmp/images.conf" <<MANIFEST
# name | containerfile | licenses
svc-a | a/Containerfile | Apache-2.0 AND CC-BY-4.0
svc-b | b/Containerfile | GPL-3.0-or-later
MANIFEST
: >"$calls"
expect_ok "images: build" withstubs "$release" images build --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --source-url https://github.com/org/repo --context .
if grep -qF 'podman build -f a/Containerfile --label org.opencontainers.image.source=https://github.com/org/repo --label org.opencontainers.image.version=1.2.3 --label org.opencontainers.image.licenses=Apache-2.0 AND CC-BY-4.0 -t ghcr.io/org/svc-a:1.2.3 .' "$calls" \
  && grep -qF -- '-t ghcr.io/org/svc-b:1.2.3 .' "$calls"; then ok "images: build arguments and order"; else bad "images: build arguments and order"; cat "$calls"; fi
: >"$calls"
expect_ok "images: push with login" env REGISTRY_USER=bot REGISTRY_TOKEN=tok PATH="$tmp/bin:$PATH" "$release" images push --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --login-host ghcr.io
if grep -qx 'podman login ghcr.io -u bot --password-stdin' "$calls" && grep -qx 'stdin=tok' "$calls"; then ok "images: login uses stdin"; else bad "images: login uses stdin"; cat "$calls"; fi
if [ "$(grep -c '^podman push ' "$calls")" = 4 ] && grep -qx 'podman tag ghcr.io/org/svc-b:1.2.3 ghcr.io/org/svc-b:latest' "$calls"; then ok "images: push version and latest"; else bad "images: push version and latest"; cat "$calls"; fi
expect_fail "images: login without credentials fails" env -u REGISTRY_USER -u REGISTRY_TOKEN PATH="$tmp/bin:$PATH" "$release" images push --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --login-host ghcr.io
expect_fail "images: bad mode" "$release" images explode

# ---- entry ----
expect_ok "entry: help lists subcommands" "$release" help
expect_out "entry: help mentions meta" "meta"
expect_fail "entry: unknown subcommand" "$release" nope

echo
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
