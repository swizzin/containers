# ruTorrent

[![ruTorrent](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Frutorrent%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=ruTorrent)](https://github.com/Novik/ruTorrent/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

ruTorrent with PHP-FPM and the tools its plugins use. There is no rTorrent or
web server in this image: it runs next to the [rtorrent](../rtorrent/README.md)
image and an nginx, and the compose file below sets up all three.

## Quick start

Copy [`compose/`](compose/) somewhere, then:

```sh
mkdir -p config data/downloads/rtorrent srv run/php run/rtorrent
docker compose up -d
```

Open http://localhost:8080/rutorrent/. Downloads go to
`data/downloads/rtorrent`.

Set `PUID` and `PGID` to the owner of those directories (default
`1000:1000`). The web UI has no login of its own, so it only listens on
localhost. Put your own auth in front before you expose it.

## Tags

`latest` is `slim`.

| tag | what it is |
|---|---|
| `slim` | ruTorrent and the tools its default plugins use |
| `full` | adds `ffmpeg` and `sox`, for the screenshots and spectrogram plugins |

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. To stay on one release, use `<version>-slim` or
`<version>-full`, or pin the digest. Only the latest version of each tag
receives weekly bumps.

ruTorrent and rTorrent are bumped together and tested as a pair, so update
the rtorrent image at the same time.

## Environment variables

| variable | default | what it does |
|---|---|---|
| `UMASK` | unset | permissions for new files; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |
| `RU_PUBLIC_URL` | unset | the feeds plugin's public URL, when a proxy rewrites the path |

## Layout

| path | what it is |
|---|---|
| `/config/rutorrent/share/` | settings, uploaded torrents, per-user data |
| `/config/rutorrent/users/<user>/` | that user's `plugins.ini` and plugin configs |
| `/config/rutorrent/plugins-extra/` | your own plugins |
| `/config/rutorrent/themes-extra/` | your own themes |
| `/data/downloads/` | where the directory pickers start |
| `/srv/rutorrent/` | the copy of ruTorrent that nginx serves |
| `/run/php/fpm.sock` | PHP-FPM's socket, for nginx |
| `/run/rtorrent/rpc.sock` | rTorrent's socket, from the rtorrent container |

All three containers have to run in the same group, so they can reach each
other's sockets.

## Plugins

These are on by default: `diskspace`, `seedingtime`, `uploadeta`, `trafic`,
`theme`, `httprpc`, `geoip`, `create` and `_task`. Every other bundled plugin
ships off. Turn them on in Settings → Plugins.

`throttle` stays off on purpose: while it is on, it caps an unlimited rate at
about 2.6 Gbit/s. Turn it on only when you want a cap.

To add your own, drop a plugin directory in `/config/rutorrent/plugins-extra/`
or a theme in `/config/rutorrent/themes-extra/`. They are copied in on the
next start, over any bundled one of the same name.

## Sonarr and Radarr

Add an rTorrent download client pointing at `http://<host>:8080/RPC2`.

`/RPC2` is a full command channel into rTorrent. Never expose it without auth.

## More

- [How the image works](docs/design.md): the shared tree, configuration,
  plugins, themes, GeoIP and the rTorrent version pairing
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

ruTorrent is GPL-3.0-or-later, and so is this image. The bundled themes,
plugins and tools carry their own licences; see
[the full list](docs/licences.md).

Country data for the GeoIP plugin is DB-IP Lite by [DB-IP](https://db-ip.com),
licensed under CC BY 4.0.
