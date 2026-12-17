# Calibre-Web

[![Calibre-Web](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Fcalibre-web%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=Calibre-Web)](https://github.com/janeczku/calibre-web/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

Calibre-Web, the web interface for a [Calibre](https://calibre-ebook.com/)
library. Calibre itself is not included, so converting between formats is not
available.

## Tags

| tag | what it is |
|---|---|
| `latest`, `<version>`, `<minor>` | the only image |

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. Only the latest version of each tag receives
weekly bumps. Pin the digest if the image has to stay the same.

## Running it

Create `config` and `books` owned by the user the container runs as, then:

```sh
docker run -d \
  --name calibre-web \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v ./config:/config \
  -v ./books:/books \
  -p 8083:8083 \
  ghcr.io/swizzin/calibre-web:latest
```

Open http://localhost:8083 and log in as `admin` with the password `admin123`.
Change it, then set *Calibre Database Directory* to `/books`.

The directory needs a Calibre library, which is a `metadata.db`. If you don't
have one, the image includes an empty one:

```sh
docker exec calibre-web cp /usr/share/calibre-web/empty-library/metadata.db /books/
```

### Environment variables

| variable | default | what it does |
|---|---|---|
| `CALIBRE_PORT` | `8083` | the web port |
| `UMASK` | unset | permissions for new files; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

### Layout

| path | what it is |
|---|---|
| `/config/app.db` | Calibre-Web's settings and users |
| `/config/cache/` | the thumbnail cache |
| `/usr/share/calibre-web/empty-library/metadata.db` | an empty Calibre library |

The image runs as any uid:gid and only writes to `/config` and `/tmp`, so
`--read-only` works. Mount your library wherever you like; `/books` is only an
example.

### Under a path prefix

Have the proxy strip the prefix and send it in `X-Script-Name`:

```
proxy_set_header X-Script-Name /books;
proxy_pass http://calibre-web:8083;
```

## More

- [How the image works](docs/design.md): the library, the environment and
  what a full image would need
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

Calibre-Web is GPL-3.0-or-later, and so is this image. See
[the full list](docs/licences.md) for what else it includes.
