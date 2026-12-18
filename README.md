<div align="center">

## containers

_Optimized seedbox images, built from source_

[![ci failing](https://img.shields.io/github/issues-search/swizzin/containers?query=is%3Aopen%20label%3Aci-failing&label=ci%20failing)](https://github.com/swizzin/containers/issues?q=is%3Aopen+label%3Aci-failing)
[![license](https://img.shields.io/github/license/swizzin/containers)](https://github.com/swizzin/containers/blob/main/LICENSE)
[![renovate](https://img.shields.io/badge/renovate-enabled-brightgreen?logo=renovatebot)](https://github.com/renovatebot/renovate)

</div>

These are the images [s5n](https://github.com/swizzin/s5n) runs. They work
fine without it. Browse them on the
[packages page](https://github.com/orgs/swizzin/packages?repo_name=containers),
or pick one below.

> This README shows on every package page. Each image's own docs are linked
> in the table.

| package | what it is |
|---|---|
| [qbittorrent](https://github.com/swizzin/containers/tree/main/apps/qbittorrent) | qBittorrent, static, on libtorrent 1.2 or 2.1, with a `10g` profile |
| [deluge](https://github.com/swizzin/containers/tree/main/apps/deluge) | Deluge daemon and web UI, on libtorrent 2.1 or 1.2 |
| [rtorrent](https://github.com/swizzin/containers/tree/main/apps/rtorrent) | rTorrent, headless |
| [rutorrent](https://github.com/swizzin/containers/tree/main/apps/rutorrent) | ruTorrent with PHP-FPM and its plugin tools, `slim` or `full` |
| [calibre-web](https://github.com/swizzin/containers/tree/main/apps/calibre-web) | the web interface for a Calibre library |
| [jfa-go](https://github.com/swizzin/containers/tree/main/apps/jfa-go) | invites and accounts for a Jellyfin server |
| [toolbox](https://github.com/swizzin/containers/tree/main/apps/toolbox) | seedbox command-line tools at a shell |

## How we build

We try to produce optimized images where possible.

- **Built from source.** The torrent clients are compiled here rather than
  installed from a package, and linked with mimalloc. qBittorrent is fully
  static, and its libtorrent ships with tuned defaults.
- **Native builds.** Each architecture is compiled on its own runner, so
  nothing is emulated.
- **Rootless.** Every image runs as any uid:gid with a read-only root
  filesystem. State lives in `/config` and scratch in `/tmp`.
- **No s6.** PID 1 is the app itself or tini.
- **No secrets or config baked in.** First-run credentials and configuration
  are the deploying tool's job.
- **Rolling.** Updates merge on their own once the build and tests are green.

## Tags

Every image has `latest`, a version tag and a minor tag. Images with variants
(libtorrent line, profile, `slim`/`full`) also have a tag per variant, like
`lt2.1` or `full`; each image's docs list them. Each tag is multi-arch (amd64 and arm64) and kept up to date with weekly
dependency bumps. Only the latest version of each tag receives weekly bumps.

Tags move. If you need the image itself to stay the same, pin the digest:

| image | stays the same? |
|---|---|
| `ghcr.io/swizzin/qbittorrent:lt2.1` | no |
| `ghcr.io/swizzin/qbittorrent:<version>-lt2.1` | no |
| `ghcr.io/swizzin/qbittorrent:<version>-lt2.1@sha256:…` | yes |
| `ghcr.io/swizzin/qbittorrent:sha-<commit>-lt2.1` | yes |

[Renovate](https://github.com/renovatebot/renovate) can keep a digest pin up
to date for you.

## Running rootless

Pick any user and group, and make sure the `/config` volume is owned by it.

### Docker Compose

```yaml
services:
  qbittorrent:
    image: ghcr.io/swizzin/qbittorrent:lt2.1
    user: 1000:1000
    read_only: true
    tmpfs:
      - /tmp
    volumes:
      - ./config:/config
```

### Kubernetes

```yaml
spec:
  securityContext:
    runAsUser: 1000
    runAsGroup: 1000
    fsGroup: 1000
  containers:
    - name: qbittorrent
      image: ghcr.io/swizzin/qbittorrent:lt2.1
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: [ALL]
      volumeMounts:
        - { name: config, mountPath: /config }
        - { name: tmp, mountPath: /tmp }
  volumes:
    - { name: tmp, emptyDir: {} }
    # config: your PVC
```

Every image passes Pod Security `restricted`.

### Time zone and umask

Every image honours `TZ` (for example `TZ=Europe/Paris`). Every image except
jfa-go honours `UMASK`. Set `UMASK=002` when other apps in the same group,
like Sonarr or Radarr, need to move or delete your downloads.

## Verifying an image

Every image is signed with [cosign](https://github.com/sigstore/cosign) in
keyless mode. Verify the digest, not the tag:

```sh
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/containers/\.github/workflows/(apps(-image)?|qbittorrent-(build|image))\.yml@refs/heads/main$' \
  ghcr.io/swizzin/<image>@sha256:<digest>
```

qBittorrent images from before the repository was renamed use a different
identity; see the [qBittorrent docs](https://github.com/swizzin/containers/blob/main/apps/qbittorrent/docs/verifying.md#verifying-a-published-image).

## Contributing

[How this repository works](https://github.com/swizzin/containers/blob/main/docs/repo.md)
covers the layout, the workflows and how pins move.

## AI disclosure

Built with substantial help from AI coding assistants. The maintainer directs
the design, reviews the work, and is responsible for every commit.

## Licence

The Dockerfiles, scripts, workflows and patches here are Apache-2.0. The
images are not: each one carries its app's licence. Each image's docs list
its licences and what it redistributes.
