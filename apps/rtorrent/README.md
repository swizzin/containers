# rTorrent

[![rTorrent](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Frtorrent%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=rTorrent)](https://github.com/rakshasa/rtorrent/releases)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

rTorrent built from source on Alpine, with mimalloc and LTO. Headless, with
XML-RPC over a socket and no ncurses.

For a web UI, run it with the
[rutorrent](https://github.com/swizzin/containers/tree/main/apps/rutorrent)
image. Its compose file sets up both.

## Tags

| tag | what it is |
|---|---|
| `latest`, `<version>`, `<minor>` | the only image |

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. Only the latest version of each tag receives
weekly bumps. Pin the digest if the image has to stay the same.

rTorrent and ruTorrent are bumped together and tested as a pair, so update
the rutorrent image at the same time.

## Running it

Create the directories first, owned by the user the container runs as:

```sh
mkdir -p config data/downloads/rtorrent run/rtorrent
docker run -d \
  --name rtorrent \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v ./config:/config \
  -v ./data:/data \
  -v ./run/rtorrent:/run/rtorrent \
  -p 51413:51413 -p 51413:51413/udp \
  ghcr.io/swizzin/rtorrent:latest
```

The image runs as any uid:gid and only writes to `/config`, `/tmp` and the
socket directory, so `--read-only` works.

### Environment variables

| variable | default | what it does |
|---|---|---|
| `UMASK` | unset | permissions for new files; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

### Layout

| path | what it is |
|---|---|
| `/app/rtorrent.rc.example` | the config the image starts with |
| `/config/sessions/` | session files, one per torrent |
| `/data/downloads/rtorrent/` | where the example config downloads to |
| `/run/rtorrent/rpc.sock` | XML-RPC over SCGI, mode `0660` |
| `/srv/rutorrent/` | ruTorrent's files, when it runs alongside |

## Configuration

The image starts with `/app/rtorrent.rc.example`. To use your own, mount it and
pass it as the command:

```sh
docker run ... ghcr.io/swizzin/rtorrent:latest -n -o import=/config/rtorrent.rc
```

Start from the example. Keep `system.daemon.set = true`, the socket, and the
`mkdir` for the session directory, which rTorrent will not create itself.

rTorrent 0.16 renamed many commands. Use the current names, such as
`network.listen.port.range.set` and `d.multicall`, since the old ones are not
available. [The design notes](docs/design.md#016s-rpc-renames) list the ones
easy to get wrong.

### With ruTorrent

Mount ruTorrent's files at `/srv/rutorrent` in this container too. Plugins
like autotools, ratio and scheduler make rTorrent run PHP on those files, so
the image includes the PHP CLI.

Both containers need to be in the same group to share the socket.

## More

- [How the image works](docs/design.md): the rc, the build, DNS, the allocator
  and the 0.16 command names
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

rTorrent is GPL-2.0-or-later, and so is this image. See
[the full list](docs/licences.md) for what else it includes.
