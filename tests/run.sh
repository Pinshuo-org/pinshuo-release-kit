#!/usr/bin/env bash
# Local tests: run each subcommand's success and failure cases with the fake adapter (lib/host-fake.sh). No network and no gh needed.
# Usage: tests/run.sh
# shellcheck disable=SC2015,SC1091,SC2012  # ok/bad never fail; the dynamic source and ls are harmless in tests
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

# expect_ok NAME CMD... / expect_fail NAME CMD... (on failure, the output goes to $tmp/out)
expect_ok() {
  local name="$1"; shift
  if "$@" >"$tmp/out" 2>&1; then ok "$name"; else bad "$name"; sed 's/^/     /' "$tmp/out"; fi
}
expect_fail() {
  local name="$1"; shift
  if "$@" >"$tmp/out" 2>&1; then bad "$name (should have failed)"; else ok "$name"; fi
}
expect_out() { # NAME TEXT: the output of the previous command must contain TEXT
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

# ---- stage 3: channel helpers (fake tools in $tmp/bin, calls recorded in $tmp/calls) ----
mkdir -p "$tmp/bin"
calls="$tmp/calls"
mkdir -p "$tmp/aurrepos" "$tmp/empty"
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

# publish-aur (podman, curl and git are fakes or recording wrappers; the AUR is replaced by local bare repositories)
mkdir -p "$tmp/aurbin"
cat >"$tmp/aurbin/podman" <<PODMAN
#!/usr/bin/env bash
echo "podman \$*" >>"$calls"
for a in "\$@"; do
  case "\$a" in *:/pkg) printf 'pkgbase = stub\n' >"\${a%:/pkg}/.SRCINFO" ;; esac
done
PODMAN
cat >"$tmp/aurbin/curl" <<CURL
#!/usr/bin/env bash
echo "curl \$*" >>"$calls"
out=""; for ((i=1;i<=\$#;i++)); do [ "\${!i}" = -o ] && { j=\$((i+1)); out=\${!j}; }; done
printf 'tarball-bytes' >"\$out"
CURL
cat >"$tmp/aurbin/git" <<GIT
#!/usr/bin/env bash
if [ -n "\${GIT_SSH_COMMAND:-}" ]; then
  keyfile=\$(sed -n 's/.* -i \([^ ]*\) .*/\1/p' <<<"\$GIT_SSH_COMMAND")
  echo "gitkey \$1 mode=\$(stat -c %a "\$keyfile") content=\$(cat "\$keyfile")" >>"$calls"
  echo "\$keyfile" >"$tmp/aur.keypath"
fi
exec $(command -v git) "\$@"
GIT
chmod +x "$tmp"/aurbin/*
aurstubs() { PATH="$tmp/aurbin:$PATH" "$@"; }
printf "pkgname=demo\npkgver=0.0.0\npkgrel=7\nsha256sums=('SKIP')\n" >"$tmp/PKGBUILD.a"
printf "pkgname=demo-ibus\npkgver=0.0.0\npkgrel=7\nsha256sums=('SKIP')\n" >"$tmp/PKGBUILD.b"
tarsum="$(printf 'tarball-bytes' | sha256sum | awk '{print $1}')"
aurargs=(publish-aur --version 1.2.3 --source-url 'https://example.invalid/v{version}.tar.gz' --package demo="$tmp/PKGBUILD.a" --package demo-ibus="$tmp/PKGBUILD.b" --work "$tmp/aurwork")

: >"$calls"
expect_ok "aur: dry run needs no key" env -u AUR_SSH_PRIVATE_KEY PATH="$tmp/aurbin:$PATH" "$release" "${aurargs[@]}" --dry-run
grep -q '^pkgver=1.2.3$' "$tmp/aurwork/demo/PKGBUILD" && grep -q '^pkgrel=1$' "$tmp/aurwork/demo-ibus/PKGBUILD" \
  && grep -q "^sha256sums=('$tarsum')\$" "$tmp/aurwork/demo-ibus/PKGBUILD" && [ -f "$tmp/aurwork/demo/.SRCINFO" ] \
  && ok "aur: PKGBUILD stamped and .SRCINFO written" || { bad "aur: PKGBUILD stamped and .SRCINFO written"; cat "$tmp/aurwork/demo/PKGBUILD"; }
[ "$(grep -c '^curl ' "$calls")" = 1 ] && grep -q 'curl .* https://example.invalid/v1.2.3.tar.gz' "$calls" && ok "aur: source downloaded once from the substituted URL" || { bad "aur: source downloaded once from the substituted URL"; cat "$calls"; }
grep -q '^pkgver=0.0.0$' "$tmp/PKGBUILD.a" && ok "aur: repository PKGBUILD untouched" || bad "aur: repository PKGBUILD untouched"
: >"$calls"
expect_ok "aur: unset key is skipped" env -u AUR_SSH_PRIVATE_KEY PATH="$tmp/aurbin:$PATH" "$release" "${aurargs[@]}" --git-name bot --git-email bot@example.invalid
[ ! -s "$calls" ] && ok "aur: nothing ran when skipped" || bad "aur: nothing ran when skipped"
expect_fail "aur: pushing needs a committer" env AUR_SSH_PRIVATE_KEY=K PATH="$tmp/aurbin:$PATH" "$release" "${aurargs[@]}"
expect_fail "aur: malformed --package rejected" "$release" publish-aur --version 1.2.3 --source-url x --package nofile --dry-run
expect_fail "aur: missing PKGBUILD rejected" "$release" publish-aur --version 1.2.3 --source-url x --package demo="$tmp/none" --dry-run
expect_fail "aur: bad version rejected" "$release" publish-aur --version 1.2 --source-url x --package demo="$tmp/PKGBUILD.a" --dry-run
for p in demo demo-ibus; do git init -q --bare -b master "$tmp/aurrepos/$p.git"; done
expect_ok "aur: push" env AUR_SSH_PRIVATE_KEY=SECRETKEY PATH="$tmp/aurbin:$PATH" "$release" "${aurargs[@]}" --git-name "Rel Bot" --git-email bot@example.invalid --aur-url "file://$tmp/aurrepos"
grep -q 'gitkey clone mode=600 content=SECRETKEY' "$calls" && ok "aur: key file mode 600 with the key" || { bad "aur: key file mode 600 with the key"; cat "$calls"; }
[ ! -e "$(cat "$tmp/aur.keypath")" ] && ok "aur: key file removed afterwards" || bad "aur: key file removed afterwards"
[ "$(git -C "$tmp/aurrepos/demo-ibus.git" log master --format='%an <%ae> %s')" = "Rel Bot <bot@example.invalid> Update to 1.2.3" ] \
  && git -C "$tmp/aurrepos/demo.git" show master:PKGBUILD | grep -q '^pkgver=1.2.3$' \
  && git -C "$tmp/aurrepos/demo.git" show master:.SRCINFO | grep -q 'pkgbase = stub' && ok "aur: both packages committed to their AUR repositories" || bad "aur: both packages committed to their AUR repositories"
expect_ok "aur: unchanged push" env AUR_SSH_PRIVATE_KEY=SECRETKEY PATH="$tmp/aurbin:$PATH" "$release" "${aurargs[@]}" --git-name "Rel Bot" --git-email bot@example.invalid --aur-url "file://$tmp/aurrepos"
expect_out "aur: reports up to date" "already up to date"
[ "$(git -C "$tmp/aurrepos/demo.git" rev-list --count master)" = 1 ] && ok "aur: no second commit when unchanged" || bad "aur: no second commit when unchanged"

# gpg-import (needs gpg on this machine)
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

# fetch-assets and upload-assets --file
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

# upload-ppa (debsign and dput are fakes; gpg is real but is not called)
for tool in debsign dput; do
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\n' "$tool" "$calls" >"$tmp/bin/$tool"
  chmod +x "$tmp/bin/$tool"
done
mkdir -p "$tmp/ppa"
touch "$tmp/ppa/demo_1.2.3-1~resolute1_source.changes" "$tmp/ppa/demo_1.2.3-1~noble1_source.changes" "$tmp/ppa/other_9_source.changes"
: >"$calls"
expect_ok "ppa: signs and uploads each changes file of the source" withstubs "$release" upload-ppa --ppa ppa:owner/name --key ABCD --dir "$tmp/ppa" --source demo --passphrase-file "$tmp/pf"
[ "$(grep -c '^debsign ' "$calls")" = 2 ] && [ "$(grep -c '^dput ppa:owner/name ' "$calls")" = 2 ] && ! grep -q other_9 "$calls" && ok "ppa: only the named source, once each" || { bad "ppa: only the named source, once each"; cat "$calls"; }
grep -q -- "^debsign --no-conf -S -kABCD -pgpg --batch --pinentry-mode loopback --passphrase-file $tmp/pf " "$calls" && ok "ppa: debsign arguments" || { bad "ppa: debsign arguments"; cat "$calls"; }
: >"$calls"
expect_ok "ppa: dry run simulates" withstubs "$release" upload-ppa --ppa ppa:owner/name --key ABCD --dir "$tmp/ppa" --source demo --dry-run
grep -q '^dput --simulate ppa:owner/name ' "$calls" && ok "ppa: dput --simulate" || bad "ppa: dput --simulate"
expect_fail "ppa: bad target rejected" withstubs "$release" upload-ppa --ppa owner/name --key ABCD --dir "$tmp/ppa" --source demo
expect_fail "ppa: no matching changes fails" withstubs "$release" upload-ppa --ppa ppa:owner/name --key ABCD --dir "$tmp/ppa" --source nothing
expect_fail "ppa: --source is required" withstubs "$release" upload-ppa --ppa ppa:owner/name --key ABCD --dir "$tmp/ppa"

# apt-repo (needs apt-ftparchive, dpkg-deb and gpg; skipped on this machine if they are missing)
if command -v apt-ftparchive >/dev/null && command -v dpkg-deb >/dev/null && command -v gpg >/dev/null; then
  mkdir -p "$tmp/debs2"
  for p in demo-fcitx5 demo-ibus; do
    mkdir -p "$tmp/pkgtree/$p/DEBIAN"
    printf 'Package: %s\nVersion: 1.2.3\nArchitecture: amd64\nMaintainer: t <t@example.invalid>\nDescription: test\n' "$p" >"$tmp/pkgtree/$p/DEBIAN/control"
    dpkg-deb --build "$tmp/pkgtree/$p" "$tmp/debs2/${p}_1.2.3_amd64.deb" >/dev/null
  done
  gh3="$(mktemp -d)"
  chmod 700 "$gh3"
  export GNUPGHOME="$gh3"
  gpg --batch --quiet --passphrase '' --quick-generate-key "apt-test@example.invalid" default default never 2>/dev/null
  aptkey="$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')"
  expect_ok "apt-repo: builds the repository" "$release" apt-repo --debs "$tmp/debs2" --out "$tmp/site" --key "$aptkey" --pool demo --origin Demo \
    --base-url https://example.invalid/apt --note "Debian 13 or later, amd64." --install 'sudo apt install demo-fcitx5   # fcitx5' --install 'sudo apt install demo-ibus'
  [ "$(ls "$tmp/site/pool/main/d/demo/" | wc -l)" = 2 ] && ok "apt-repo: debs under pool/main/<initial>/<pool>" || bad "apt-repo: debs under pool/main/<initial>/<pool>"
  grep -qx 'Origin: Demo' "$tmp/site/dists/stable/Release" && grep -qx 'Label: Demo' "$tmp/site/dists/stable/Release" && grep -qx 'Description: Demo packages' "$tmp/site/dists/stable/Release" \
    && grep -qx 'Architectures: amd64' "$tmp/site/dists/stable/Release" && ok "apt-repo: Release fields" || { bad "apt-repo: Release fields"; cat "$tmp/site/dists/stable/Release"; }
  grep -c '^Package: demo-' "$tmp/site/dists/stable/main/binary-amd64/Packages" | grep -qx 2 && ok "apt-repo: Packages lists both" || bad "apt-repo: Packages lists both"
  gpg --batch --verify "$tmp/site/dists/stable/InRelease" >/dev/null 2>&1 && gpg --batch --verify "$tmp/site/dists/stable/Release.gpg" "$tmp/site/dists/stable/Release" >/dev/null 2>&1 \
    && ok "apt-repo: InRelease and Release.gpg verify" || bad "apt-repo: InRelease and Release.gpg verify"
  [ -s "$tmp/site/demo-archive-keyring.gpg" ] && [ -s "$tmp/site/demo-archive-keyring.asc" ] && [ -f "$tmp/site/.nojekyll" ] && ok "apt-repo: default keyring names and .nojekyll" || bad "apt-repo: default keyring names and .nojekyll"
  idx="$tmp/site/index.html"
  grep -q '<title>Demo APT repository</title>' "$idx" && grep -q '<p>Debian 13 or later, amd64.</p>' "$idx" \
    && grep -qF 'curl -fsSL https://example.invalid/apt/demo-archive-keyring.gpg | sudo tee /usr/share/keyrings/demo-archive-keyring.gpg &gt;/dev/null' "$idx" \
    && grep -qF 'echo "deb [signed-by=/usr/share/keyrings/demo-archive-keyring.gpg] https://example.invalid/apt stable main" | sudo tee /etc/apt/sources.list.d/demo.list' "$idx" \
    && grep -qx 'sudo apt install demo-fcitx5   # fcitx5' "$idx" && grep -qx 'sudo apt install demo-ibus' "$idx" && ok "apt-repo: index.html instructions" || { bad "apt-repo: index.html instructions"; cat "$idx"; }
  expect_fail "apt-repo: non-empty output directory rejected" "$release" apt-repo --debs "$tmp/debs2" --out "$tmp/site" --key "$aptkey" --pool demo --origin Demo
  expect_fail "apt-repo: empty debs directory rejected" "$release" apt-repo --debs "$tmp/empty" --out "$tmp/site2" --key "$aptkey" --pool demo --origin Demo
  expect_fail "apt-repo: --pool is required" "$release" apt-repo --debs "$tmp/debs2" --out "$tmp/site3" --key "$aptkey" --origin Demo
  expect_ok "apt-repo: custom names" "$release" apt-repo --debs "$tmp/debs2" --out "$tmp/site4" --key "$aptkey" --pool demo --origin Demo --label L --description D --list-name lst --keyring-name kr
  [ -s "$tmp/site4/kr.gpg" ] && grep -qx 'Label: L' "$tmp/site4/dists/stable/Release" && grep -q 'sources.list.d/lst.list' "$tmp/site4/index.html" && ok "apt-repo: label, list and keyring overrides" || bad "apt-repo: label, list and keyring overrides"
  unset GNUPGHOME
  rm -rf "$gh3"
else
  echo "skip apt-repo tests (no apt-ftparchive/dpkg-deb)"
fi

# images
cat >"$tmp/images.conf" <<MANIFEST
# name | containerfile | licenses
svc-a | a/Containerfile | Apache-2.0 AND CC-BY-4.0
svc-b | b/Containerfile | GPL-3.0-or-later
svc-c | c/Containerfile | Apache-2.0 | ENGINE=azure MODE=slim
MANIFEST
: >"$calls"
expect_ok "images: build" withstubs "$release" images build --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --source-url https://github.com/org/repo --context .
if grep -qF 'podman build -f a/Containerfile --label org.opencontainers.image.source=https://github.com/org/repo --label org.opencontainers.image.version=1.2.3 --label org.opencontainers.image.licenses=Apache-2.0 AND CC-BY-4.0 -t ghcr.io/org/svc-a:1.2.3 .' "$calls" \
  && grep -qF -- '-t ghcr.io/org/svc-b:1.2.3 .' "$calls" \
  && grep -qF 'podman build -f c/Containerfile --build-arg ENGINE=azure --build-arg MODE=slim --label' "$calls"; then ok "images: build arguments and order"; else bad "images: build arguments and order"; cat "$calls"; fi
: >"$calls"
expect_ok "images: push with login" env REGISTRY_USER=bot REGISTRY_TOKEN=tok PATH="$tmp/bin:$PATH" "$release" images push --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --login-host ghcr.io
if grep -qx 'podman login ghcr.io -u bot --password-stdin' "$calls" && grep -qx 'stdin=tok' "$calls"; then ok "images: login uses stdin"; else bad "images: login uses stdin"; cat "$calls"; fi
if [ "$(grep -c '^podman push ' "$calls")" = 6 ] && grep -qx 'podman tag ghcr.io/org/svc-b:1.2.3 ghcr.io/org/svc-b:latest' "$calls"; then ok "images: push version and latest"; else bad "images: push version and latest"; cat "$calls"; fi
rm -f "$calls"
expect_ok "images: push --no-latest" env PATH="$tmp/bin:$PATH" "$release" images push --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --no-latest
if [ "$(grep -c '^podman push ' "$calls")" = 3 ] && ! grep -q ':latest' "$calls"; then ok "images: --no-latest pushes the version only"; else bad "images: --no-latest pushes the version only"; cat "$calls"; fi
expect_fail "images: login without credentials fails" env -u REGISTRY_USER -u REGISTRY_TOKEN PATH="$tmp/bin:$PATH" "$release" images push --manifest "$tmp/images.conf" --version 1.2.3 --registry ghcr.io/org --login-host ghcr.io
printf 'svc | a/Containerfile | MIT | bad arg\n' >"$tmp/images-bad.conf"
expect_fail "images: bad build arg" withstubs "$release" images build --manifest "$tmp/images-bad.conf" --version 1.2.3 --registry ghcr.io/org --source-url https://x --context .
expect_fail "images: bad mode" "$release" images explode

# ---- entry ----
expect_ok "entry: help lists subcommands" "$release" help
expect_out "entry: help mentions meta" "meta"
expect_fail "entry: unknown subcommand" "$release" nope

echo
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
