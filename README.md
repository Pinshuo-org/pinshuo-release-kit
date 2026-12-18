English · [简体中文](README.zh-CN.md)

# pinshuo-release-kit

Release tooling for Pinshuo: packaging and publishing logic for each platform, as bash subcommands that do not depend on any CI platform. GitHub Actions, local machines and other CI systems all call the same entry point, and the platform-specific operations are kept in one adapter layer.

License: Apache-2.0, see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).

## Usage

```bash
bin/release help                      # list subcommands
bin/release meta --tag v1.2.3 --output "$GITHUB_OUTPUT"
bin/release collect-assets --dest assets --label RPM 'dist/pkg-[0-9]*.rpm'
bin/release checksums --dir release-assets '*.exe' '*.rpm' '*.deb'
bin/release upload-assets --tag v1.2.3 --dir release-assets
bin/release verify-assets --tag v1.2.3 --version 1.2.3 --expect .release/assets.expect \
  --checksums SHA256SUMS --download '*.exe' --download SHA256SUMS
```

| Subcommand | Purpose |
| --- | --- |
| `meta` | Validates the tag, works out the version and the ref to check out; the release must already exist |
| `collect-assets` | Finds exactly one file matching a glob and copies it (optionally renamed); fails if there are too many or too few matches |
| `stamp-version` | Writes the marked version variable in a script to the release version, and reads it back to check |
| `checksums` | Generates `SHA256SUMS` for a set of files; fails if any pattern matches nothing |
| `upload-assets` | Attaches the files in a directory to a release |
| `verify-assets` | Checks the release's asset names against an expected list, and verifies the downloaded files against `SHA256SUMS` |
| `fetch-assets` | Downloads the matching assets of one release (or of all published releases) to a directory; no match is not a failure |
| `configured` | Checks that the secrets and variables a channel release needs are set; outputs `enabled=true/false`; missing configuration does not fail the release |
| `gpg-import` | Imports the GPG private key from an environment variable into a new keyring; writes a sourceable file defining `GNUPGHOME`, `GPG_KEY` and `GPG_PASSPHRASE_FILE` |
| `publish-copr` | Has COPR build the RPM from the tag and waits for the result; skipped if `COPR_CONFIG` or `COPR_PROJECT` is missing |
| `publish-aur` | Pushes a new PKGBUILD version to AUR packages: writes the version and checksum, generates `.SRCINFO` in an Arch container, commits and pushes; `--dry-run` only generates; skipped if `AUR_SSH_PRIVATE_KEY` is missing |
| `apt-repo` | Builds a signed APT repository as static files (`dists/`, `pool/`, public key, and an install-instructions home page) from a set of debs |
| `upload-ppa` | Signs a source package and uploads it to a Launchpad PPA with dput (`--dry-run` only simulates) |
| `images` | `build` and `push`: builds container images from a manifest and pushes the version tag and the `latest` tag (`push --no-latest` pushes only the version tag, for pre-releases); the optional fourth manifest column is `KEY=VALUE` pairs passed as `--build-arg` |

Run each subcommand with `--help` to see its options. The format of the expected-asset list is described at the top of [`cmd/verify-assets.sh`](cmd/verify-assets.sh).

## Layout

```
bin/release        entry point, dispatches subcommands to cmd/
cmd/*.sh           subcommands; line 2 is a one-line description that the entry point lists
lib/common.sh      shared functions (error reporting, loading the adapter)
lib/host-github.sh GitHub adapter (gh)
lib/host-fake.sh   fake adapter for tests
tests/run.sh       local tests, no network
```

### Release platform adapter

Subcommands do not call `gh` directly; they only call `host_*` functions (the interface is described at the top of [`lib/host-github.sh`](lib/host-github.sh)). To use another platform, write one `lib/host-<name>.sh` and select it with `RELEASE_HOST=<name>`; the default is `github`.

## Development

```bash
tests/run.sh                                            # all tests
shellcheck -x bin/release lib/*.sh cmd/*.sh tests/run.sh
```

The [`ci.yml`](.github/workflows/ci.yml) workflow on GitHub runs the same two commands on every push to `main`, on every pull request, and on manual trigger.

## Status

The generic logic from stages 1 to 3 has been moved here and is used by the releases of [`pinshuo-mini`](https://github.com/Pinshuo-org/pinshuo-mini). Product-specific values (package names, PKGBUILD paths, source package URLs, the repository Origin, and so on) are command-line arguments; the product repositories keep only the build scripts that belong to them (per-platform packaging, generating PPA source packages). The channel release commands (`images`, `publish-copr`, `publish-aur`, `apt-repo`, `upload-ppa`) depend on real secrets, run only for tagged releases, and have not yet been run in a real release. `apt-repo` was compared file by file with the script that used to live in the product, and its output is identical.
