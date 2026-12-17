# jfa-go

[![jfa-go](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Fjfa-go%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=jfa-go)](https://github.com/hrfee/jfa-go/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

jfa-go invites people to a [Jellyfin](https://jellyfin.org/) server and manages
their accounts. Built from source as a single static binary on distroless.

## Tags

| tag | what it is |
|---|---|
| `latest`, `<version>`, `<minor>` | the only image |

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. Only the latest version of each tag receives
weekly bumps. Pin the digest if the image has to stay the same.

## Running it

Create `config` owned by the user the container runs as, then:

```sh
docker run -d \
  --name jfa-go \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v ./config:/config \
  -p 8056:8056 \
  ghcr.io/swizzin/jfa-go:latest
```

Open http://localhost:8056 to run the setup wizard. It asks for your Jellyfin
server and an admin account for jfa-go to sign in with.

### Environment variables

| variable | default | what it does |
|---|---|---|
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

The image has no shell, so `UMASK` is not supported. jfa-go only writes its own
files under `/config`.

### Layout

| path | what it is |
|---|---|
| `/config/config.ini` | jfa-go's settings |
| `/config/db/` | invites, users and the rest of its data |
| `/config/backups/` | backups of `db/` |
| `/opt/jfa-go/jfa-go` | the binary |

The image runs as any uid:gid and only writes to `/config` and `/tmp`, so
`--read-only` works.

### Under a path prefix

Set both in `config.ini`, and have the proxy forward the prefix unchanged:

```ini
[ui]
url_base = /jfa-go
jfa_url = https://example.com/jfa-go
```

`jfa_url` is the public address invite links are built from.

### Updating

jfa-go's update check tells you when a new image is out. Pull it to update.

## More

- [How the image works](docs/design.md): what it writes, first start and the
  build
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

jfa-go is MIT, and so is this image. See [the full list](docs/licences.md) for
what else it includes.
