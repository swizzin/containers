# containers

The container images [s5n](https://github.com/swizzin/s5n) runs, built from
source and published to `ghcr.io/swizzin/`.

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

## Images

| image | what it is | tags |
|---|---|---|
| [`ghcr.io/swizzin/qbittorrent`](apps/qbittorrent/README.md) | qBittorrent 5.3.1 on libtorrent 1.2.20 or 2.1.3, static musl, in a default and a `10g` profile across amd64 and arm64 | `<qbt>-lt<line>[-10g][-znver3]`, `<qbt minor>-…`, `sha-<12>-…` (see the app's README) |
| [`ghcr.io/swizzin/calibre-web`](apps/calibre-web/README.md) | Calibre-Web 0.6.27, the web interface for a Calibre library | `0.6.27`, `0.6`, `latest`, `sha-<12>` |
| [`ghcr.io/swizzin/jfa-go`](apps/jfa-go/README.md) | jfa-go 0.6.0, the page that invites people onto a Jellyfin server | `0.6.0`, `0.6`, `latest`, `sha-<12>` |
| [`ghcr.io/swizzin/deluge`](apps/deluge/README.md) | Deluge 2.2.0, headless: the daemon and the web UI from one image, on libtorrent 2.1.3 (default) or 1.2.20 | `2.2.0`, `2.2`, `latest`, `sha-<12>`, `2.2.0-lt2.1.3`, `2.2.0-lt1.2.20`, `sha-<12>-lt<version>` |
| [`ghcr.io/swizzin/toolbox`](apps/toolbox/README.md) | Seedbox command-line tools at a shell: mkbrr, rtcontrol, ffmpeg, mkvtoolnix, par2, rclone, unrar and the usual inspection tools | `1.0.0`, `1.0`, `latest`, `sha-<12>` |
| [`ghcr.io/swizzin/rtorrent`](apps/rtorrent/README.md) | rTorrent 0.16.29 on libtorrent 0.16.29, with ruTorrent 5.3.28 and PHP-FPM, in one image run as two containers; `slim` or `full` (ffmpeg, sox) | `5.3.28`, `5.3`, `latest`, `sha-<12>`, `<version>-slim`, `<version>-full` |

qBittorrent's tags carry the libtorrent line, the profile and the CPU target
because those are build axes of that image; the simple apps have none, so their
tags are the upstream version, its minor, `latest` and the commit. A moving tag
(`latest`, a version, a minor) is re-pointed by every build of that variant; an
immutable tag (`sha-…`) is created once and never re-pushed.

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

One directory per image, `apps/<name>/`, holding its Dockerfile, its
`metadata.yaml` (the upstream version Renovate bumps), its `test.sh` (the
smoke test the generic workflows run) and its README. qBittorrent predates the
layout and keeps its own: its Dockerfile, `patches/`, `hack/` and workflow
(`.github/workflows/qbittorrent-*.yml`) are unchanged in substance, because its
build is a compile matrix rather than a single base image.

`.github/workflows/apps.yml` builds the simple apps on a push to main: each
changed app for amd64 and arm64 on native runners, its `test.sh` on each,
then the multi-arch manifests, pushed and signed. `apps-pull-request.yml` does
the build and the test for a pull request and pushes nothing. qBittorrent has
its own pair, `qbittorrent-build.yml` (the compile matrix, including the
`znver3` legs on the self-hosted runner) and `qbittorrent-image.yml` (one leg).
A pull request runs `.github/workflows/pull-request.yml` (actionlint,
shellcheck, hadolint, the tag scheme) and nothing that reaches the self-hosted
runner.

## Licence

The build scripts, Dockerfiles, workflows and libtorrent patches in this
repository are Apache-2.0 (`LICENSE`). Each image is not: qBittorrent's binary
is GPL-3.0-or-later, and Calibre-Web is GPL-3.0-or-later. Each app's README
says what its image redistributes.
