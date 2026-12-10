# containers

The container images [s5n](https://github.com/swizzin/s5n) runs, built from
source and published to `ghcr.io/swizzin/`.

You're looking at one image of this repo — its own docs:

| package | what it is | tags | variants |
|---|---|---|---|
| [`qbittorrent`](apps/qbittorrent/README.md) | qBittorrent 5.3.1 on libtorrent 1.2.20 or 2.1.3, static musl, in a default and a `10g` profile across amd64 and arm64 | `latest`, `<variant>`, `<qbt>-<variant>`, `<qbt minor>-<variant>`, `sha-<12>-<variant>[-<arch>]` | `lt1.2`, `lt1.2-10g`, `lt1.2-10g-znver3`, `lt2.1`, `lt2.1-10g`, `lt2.1-10g-znver3` |
| [`calibre-web`](apps/calibre-web/README.md) | Calibre-Web 0.6.27, the web interface for a Calibre library | `<version>`, `<minor>`, `latest`, `sha-<12>` | none |
| [`jfa-go`](apps/jfa-go/README.md) | jfa-go 0.6.0, the page that invites people onto a Jellyfin server | `<version>`, `<minor>`, `latest`, `sha-<12>` | none |
| [`deluge`](apps/deluge/README.md) | Deluge 2.2.0, headless: the daemon and the web UI from one image, on libtorrent 2.1.3 (default) or 1.2.20 | `<version>`, `<minor>`, `latest`, `<version>-<variant>`, `sha-<12>[-<variant>]` | `lt2.1.3` (default), `lt1.2.20` |
| [`toolbox`](apps/toolbox/README.md) | Seedbox command-line tools at a shell: mkbrr, rtcontrol, ffmpeg, mkvtoolnix, par2, rclone, unrar and the usual inspection tools | `<version>`, `<minor>`, `latest`, `sha-<12>` | none |
| [`rtorrent`](apps/rtorrent/README.md) | rTorrent 0.16.29 on rakshasa libtorrent 0.16.29, headless under tini, with the PHP CLI its ruTorrent-side event handlers run | `<version>`, `<minor>`, `latest`, `sha-<12>` | none |
| [`rutorrent`](apps/rutorrent/README.md) | ruTorrent 5.3.28 with PHP-FPM and every plugin tool, serving the shared tree the pod populates | `<version>`, `<minor>`, `latest`, `sha-<12>`, `<version>-<variant>`, `sha-<12>-<variant>` | `slim` (default), `full` |

A moving tag (`latest`, a version, a minor) is re-pointed by every build of that
variant; an immutable tag (`sha-…`) is created once and never re-pushed. Each
app's README has the exact tag and variant tables and says how to pin by digest.

## Every image

Every image here follows one rule, and it is what the chart's Pod Security
`restricted` namespace requires:

- **no root and no privilege:** a numeric non-root `USER`, no `privileged`, no
  host mounts, no capabilities beyond the default;
- **no s6:** PID 1 is the app itself or tini, never a supervisor that starts a
  privileged daemon;
- **runs as any uid:gid:** the chart sets `runAsUser`/`fsGroup`, so nothing in an
  image depends on the uid it was built with; state lives under `/config`, scratch
  space under `/tmp`, and the root filesystem is read-only;
- **no secrets in the image:** the first-run credentials and configuration are
  the deploying tool's job.

## Verifying a published image

Every image and manifest is signed with [cosign](https://github.com/sigstore/cosign)
in keyless mode: the signature carries a short-lived certificate from GitHub's
OIDC issuer that names the repository, workflow and commit that built it, so
there is no long-lived signing key. Verify the digest, not a moving tag.

Images built before the repository was renamed from `swizzin/qbittorrent` carry
that repository and its workflow names:

```sh
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/qbittorrent/\.github/workflows/(build|image)\.yml@refs/heads/main$' \
  ghcr.io/swizzin/qbittorrent@sha256:<digest>
```

Images built since carry `swizzin/containers` and these workflows:

```sh
# qBittorrent: the per-arch legs are qbittorrent-image.yml, the manifests
# qbittorrent-build.yml.
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/containers/\.github/workflows/qbittorrent-(build|image)\.yml@refs/heads/main$' \
  ghcr.io/swizzin/qbittorrent@sha256:<digest>

# A simple app: the per-arch legs are apps-image.yml, the manifests apps.yml.
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/containers/\.github/workflows/apps(-image)?\.yml@refs/heads/main$' \
  ghcr.io/swizzin/calibre-web@sha256:<digest>
```

## Layout

One directory per image, `apps/<name>/`, holding its Dockerfile, its `conf/`
(configuration and helper scripts copied into the image), its `patches/` (build
patches, one README row each), its `metadata.yaml` (the upstream version
Renovate bumps and the package description), its `test.sh` (the smoke test the
generic workflows run), its `testdata/` if the test has fixtures, and its
README. qBittorrent predates the layout and keeps its own build: its Dockerfile,
`conf/`, `patches/`, `hack/` and workflows
(`.github/workflows/qbittorrent-*.yml`) are unchanged in substance, because its
build is a compile matrix rather than a single base image.

`.github/workflows/apps.yml` builds the simple apps on a push to main: each
changed app for amd64 and arm64 on native runners, its `test.sh` on each,
then the multi-arch manifests, pushed and signed. `apps-pull-request.yml` does
the build and the test for a pull request and pushes nothing. qBittorrent has
its own set: `qbittorrent-build.yml` (the compile matrix, including the
`znver3` legs on the self-hosted runner), `qbittorrent-image.yml` (one leg) and
`qbittorrent-pull-request.yml` (the two baseline legs, for a pull request). A
pull request runs `.github/workflows/pull-request.yml` (actionlint, shellcheck,
hadolint, the tag scheme, the unrar gate) and `.github/workflows/renovate-pins.yml`
(the sha256s a Renovate bump leaves stale), and nothing that reaches the
self-hosted runner. `ci-failing.yml` turns a red run of those build workflows
into an issue.

## How a pin moves

A version here is an `ARG` in a Dockerfile, a `version:` or a variant's
`build_args` in an app's `metadata.yaml`, an image digest, or a libtorrent patch
pair. [Renovate](https://github.com/renovatebot/renovate) opens the pull request
for the version half; `.github/workflows/renovate-pins.yml` writes the rest on
that branch. `hack/pins.sh --write` fetches every `ADD --checksum` URL a
Dockerfile names and replaces the sha256 beside it with the file's own —
checking each variant again with its `build_args` overlaid on the Dockerfile,
and writing a variant's pair back into `metadata.yaml` where it lives.
`apps/qbittorrent/hack/lt-patches.sh` regenerates the patch pair when a
libtorrent bump moves to a release that has none. The push carries the Renovate
Pins App's token, so the build that proves the pin runs on the branch rather
than after a merge. A bump that lt-patches.sh stops on — an upstream line the
patch no longer matches — waits for a person, which is the point of the stop.

This is a rolling repository: a bump merges itself once its checks are green,
majors included, and a bump whose build fails stays red and open, which is the
whole gate. The checks are qBittorrent's baseline amd64 leg per libtorrent line,
a simple app's two architectures and `test.sh`, and the linters on every pull
request. Two `allowedVersions` rules stay, and they mark an image's identity
rather than hold a version back: each libtorrent line inside its own
major.minor, and OpenSSL on 3.5, the LTS line both lines are built against.
`unrar` is the one pin whose own tag says nothing about its contents —
linuxserver builds whatever RARLAB last published, betas included — so
`pull-request.yml`'s "unrar is a RARLAB release" job reads RARLAB's release list
and fails while that minor is a beta; the stable release's next `-ls` bump
re-runs it and passes.

Nobody watches the runs, so `.github/workflows/ci-failing.yml` reports a failure
on main or on a `renovate/` branch as one "CI failing" issue, comments on it
while it stays red, and says when main is green again. The same pin check by
hand is `hack/pins.sh --check apps/*/Dockerfile`, which exits 1 on a mismatch.
One value stays a person's: a Boost move to another minor, whose tarball name is
an `ARG` that neither Renovate nor pins.sh writes.

## Licence

The build scripts, Dockerfiles, workflows and libtorrent patches in this
repository are Apache-2.0 (`LICENSE`). Each image is not: qBittorrent's binary
is GPL-3.0-or-later, and Calibre-Web is GPL-3.0-or-later. Each app's README
says what its image redistributes.
