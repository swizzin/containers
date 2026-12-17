# Deluge

[![Deluge](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Fdeluge%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=Deluge)](https://github.com/deluge-torrent/deluge/releases)
[![libtorrent](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Fdeluge%2Fmetadata.yaml&search=LIBTORRENT_VERSION%3D%28%5B0-9.%5D%2B%29.%2A%3FLIBTORRENT_VERSION%3D%28%5B0-9.%5D%2B%29&replace=%241%20%7C%20%242&flags=s&label=libtorrent)](https://github.com/arvidn/libtorrent/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

The Deluge daemon and web UI in one image, with libtorrent compiled from source
and mimalloc. Built against libtorrent 2.1 and 1.2.

## Quick start

The daemon and the web UI run as two containers from the same image, sharing
one network and one `/config`:

```yaml
services:
  deluged:
    image: ghcr.io/swizzin/deluge:latest
    user: 1000:1000
    read_only: true
    tmpfs: [/tmp]
    environment:
      UMASK: "002"
      TZ: UTC
    volumes:
      - ./config:/config
      - ./data:/data
    ports:
      - 127.0.0.1:8112:8112
      - 51413:51413
      - 51413:51413/udp
  web:
    image: ghcr.io/swizzin/deluge:latest
    user: 1000:1000
    read_only: true
    tmpfs: [/tmp]
    environment:
      UMASK: "002"
      TZ: UTC
    network_mode: service:deluged
    command: ["/usr/local/bin/deluge-web", "-d", "-c", "/config"]
    volumes:
      - ./config:/config
```

Create `config` and `data` owned by `1000:1000`, then `docker compose up -d`.

Open http://localhost:8112 and log in with `deluge`. Change the password, then
press *Connect* in the Connection Manager. In *Preferences*, set the download
folder to `/data/downloads` and the incoming port to `51413`.

## Tags

| tag | libtorrent |
|---|---|
| `latest`, `<version>`, `<minor>` | 2.1, the default |
| `<version>-lt2.1.x` | 2.1 |
| `<version>-lt1.2.x` | 1.2 |

`x` is libtorrent's patch version, shown in the badge above.

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. Only the latest version of each tag receives
weekly bumps. Pin the digest if the image has to stay the same.

Use 2.1 unless you need 1.2. Deluge's alert thread can crash on libtorrent 1.2
under load ([deluge#4004](https://github.com/deluge-torrent/deluge/issues/4004)).

## Environment variables

| variable | default | what it does |
|---|---|---|
| `UMASK` | unset | permissions for new files; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

## Ports

| port | what it is |
|---|---|
| `8112` | the web UI and its JSON API (`POST /json`) |
| `58846` | the daemon, for the desktop thin client; localhost only by default |

The daemon only accepts local connections, so the web UI has to share its
network, as in the quick start.

## Layout

| path | what it is |
|---|---|
| `/config/core.conf` | the daemon's settings |
| `/config/web.conf` | the web UI's settings |
| `/config/auth` | the daemon's users |
| `/config/session-settings.json` | libtorrent settings, applied by `SessionSettings` (below) |
| `/config/state/` | torrents and resume data |
| `/usr/local/bin/deluged`, `/usr/local/bin/deluge-web` | the two entry points |

Deluge writes its config on first start. Nothing outside `/config` and `/tmp`
is written.

## Features

**libtorrent settings.** The image ships a `SessionSettings` plugin. Turn it on
in *Preferences → Plugins*, and it applies `/config/session-settings.json` on
every daemon start:

```json
{"send_buffer_watermark": 1048576, "alert_queue_size": 2000}
```

**Skipping the web login.** Behind a proxy with its own login, list the proxy's
network in `web.conf` and its requests skip Deluge's login:

```json
{"auth_bypass_subnets": ["10.42.0.0/16"]}
```

It is empty by default, which is upstream's behaviour.

**Under a path prefix.** Set `base` in `web.conf`, for example `/deluge`, when
the proxy forwards the prefix unchanged.

**Unpacking archives.** `unrar` is included for Deluge's Extractor plugin.

## More

- [How the image works](docs/design.md): first-start config, the web password,
  path prefixes, the patch and the libtorrent build
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

Deluge is GPL-3.0-or-later, and so is this image. It also includes libtorrent,
Boost.Python, mimalloc and unrar, each under its own licence; see
[the full list](docs/licences.md).
