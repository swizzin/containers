# qBittorrent

[![qBittorrent](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Fqbittorrent%2FDockerfile&search=ARG%20QBT_VERSION%3D%28%5B0-9.%5D%2B%29&replace=%241&label=qBittorrent)](https://github.com/qbittorrent/qBittorrent/releases)
[![libtorrent](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2F.github%2Fworkflows%2Fqbittorrent-build.yml&search=lt%3A%20%281%5C.2%5C.%5B0-9%5D%2B%29.%2A%3Flt%3A%20%282%5C.1%5C.%5B0-9%5D%2B%29&replace=%241%20%7C%20%242&flags=s&label=libtorrent)](https://github.com/arvidn/libtorrent/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/qbittorrent-build.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/qbittorrent-build.yml)

qBittorrent built from source, statically compiled on Alpine with mimalloc.
Built against libtorrent 1.2 and 2.1.

```sh
docker pull ghcr.io/swizzin/qbittorrent:latest
```

## Tags

`latest` is libtorrent 1.2 with the default profile.

| tag | libtorrent | profile |
|---|---|---|
| `lt1.2` | 1.2 | default |
| `lt1.2-10g` | 1.2 | 10g |
| `lt2.1` | 2.1 | default |
| `lt2.1-10g` | 2.1 | 10g |

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. To stay on one release, use `<version>-<variant>`
(`5.3.1-lt2.1-10g`) or pin the digest. Only the latest version of each tag
receives weekly bumps.

There are also `<minor>-<variant>` tags (`5.3-lt2.1`) and immutable
`sha-<commit>-<variant>` tags. See [the tag details](docs/tags.md) for how
each one moves.

amd64 images run on any x86-64 CPU from about 2009 on (`x86-64-v2`).

### 10 Gbit boxes

Pull the `10g` tag for the libtorrent version of your choice. If you are using
`box`, run `sudo box preset qbittorrent 10g+` to apply the rest of the
high-performance tuning.

## Running it

```sh
docker run -d \
  --name qbittorrent \
  --read-only --tmpfs /tmp \
  --user 65534:65534 \
  -v /srv/qbittorrent:/config \
  -e QBT_WEBUI_PORT=8080 \
  -e QBT_TORRENTING_PORT=51413 \
  -p 8080:8080 -p 51413:51413 -p 51413:51413/udp \
  ghcr.io/swizzin/qbittorrent:lt1.2
```

The image runs as any uid:gid and only writes to `/config` and `/tmp`, so
`--read-only` works.

### Environment variables

| variable | default | what it does |
|---|---|---|
| `QBT_WEBUI_PORT` | `8080` | WebUI port |
| `QBT_TORRENTING_PORT` | unset | peer port |
| `QBT_CONFIRM_LEGAL_NOTICE` | `1` | skips the legal notice on first start |
| `UMASK` | unset | permissions for new files; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

Any qBittorrent command-line option works as a variable: `--foo-bar` becomes
`QBT_FOO_BAR`. Ports are not baked into the image.

### Layout

| path | what it is |
|---|---|
| `/config` | the volume; also `HOME`, `XDG_CONFIG_HOME` and `XDG_DATA_HOME` |
| `/config/qBittorrent/qBittorrent.conf` | qBittorrent's settings |
| `/config/qBittorrent/logs/qbittorrent.log` | a link to the container's stdout, unless something is already there |
| `/app/qbittorrent-nox` | the binary |
| `/app/BUILD-INFO` | every version and checksum the image was built from |

The image ships no `qBittorrent.conf`. qBittorrent writes one on first start
and prints a temporary WebUI password to the log. Whatever deploys the
container should write its own first-run config, password and data paths
included.

To serve the WebUI under a path, set `WebUI\RootFolder` and have the proxy
forward the prefix unchanged. `GET /` returns `200` once the WebUI is up.

On start, the entrypoint removes a stale `lockfile` left by a killed container.

## Unpacking archives

The image includes `unrar`, `7zz` and `unzip`, plus `qbt-unpack` to extract a
finished torrent's archives into its own folder. Set *Options → Downloads →
Run external program on torrent completion* to:

```
/usr/local/bin/qbt-unpack "%F"
```

## Verifying an image

Every image is signed with cosign in keyless mode. Verify the digest, not the
tag:

```sh
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/containers/\.github/workflows/qbittorrent-(build|image)\.yml@refs/heads/main$' \
  ghcr.io/swizzin/qbittorrent@sha256:<digest>
```

Images from before the repository moved use a different identity; see
[verifying](docs/verifying.md#verifying-a-published-image).

## More

- [Tags in detail](docs/tags.md)
- [How the image is built](docs/building.md): the build matrix, patches,
  allocator, pins and building it yourself
- [Verification and CI](docs/verifying.md)
- [Third-party and licences](docs/licences.md)

## Licence

This repository is Apache-2.0. The image contains qBittorrent's binary, so the
image is `Apache-2.0 AND GPL-3.0-or-later`. If you redistribute it, keep the
notice and be able to point at the source. [Details](docs/licences.md).

## AI disclosure

Built with substantial help from AI coding assistants. The maintainer directs
the design, reviews the work, and is responsible for every commit.
