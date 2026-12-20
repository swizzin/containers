# Toolbox

[![toolbox](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2Fswizzin%2Fcontainers%2Fmain%2Fapps%2Ftoolbox%2Fmetadata.yaml&search=version%3A%20%22%28%5B0-9.%5D%2B%29%22&replace=%241&label=toolbox)](https://github.com/swizzin/containers/blob/main/apps/toolbox/metadata.yaml)
[![build](https://img.shields.io/github/actions/workflow/status/swizzin/containers/apps.yml?branch=main&label=build)](https://github.com/swizzin/containers/actions/workflows/apps.yml)

A shell with the command-line tools you want on a seedbox: creating torrents,
controlling rTorrent, inspecting media, unpacking archives and moving files.
It is not a service, so there is no port or config.

## Tags

| tag | what it is |
|---|---|
| `latest`, `<version>`, `<minor>` | the only image |

The version is the toolbox's own. It goes up when tools are added or removed.

Each of the above tags are multi-arch (amd64 and arm64) and kept up to date
with weekly dependency bumps. Only the latest version of each tag receives
weekly bumps. Pin the digest if the image has to stay the same.

## Running it

```sh
docker run --rm -it \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v ./data:/data \
  -v ./home:/home/toolbox \
  ghcr.io/swizzin/toolbox:latest
```

You get a login shell, which lists the tools. Run `toolbox-help` to see the list
again. To run one command instead, pass it after the image name.

Mount an empty directory, owned by the same user, at `/home/toolbox` to keep
shell history and tool config between sessions.

`rtcontrol --*-and-set` and the pyrosimple `PathMover` job refuse a move when the
destination resolves to the daemon's default directory or a parent, before touching the
torrent or its files.

### Tools

- **Torrents:** `mkbrr`, `rtcontrol`, `rtxmlrpc` and the other pyrosimple
  tools, `par2`
- **Media:** `mediainfo`, `ffmpeg`, `ffprobe`, mkvtoolnix, `sox`, `flac`,
  `magick`
- **Archives:** `7z`, `unrar`, `unzip`, `zstd`, `xz`
- **Transfer:** `rclone`, `rsync`, `lftp`, `aria2c`, `curl`, `wget`, `ssh`,
  `scp`, `sftp`
- **Inspecting:** `jq`, `yq`, `sqlite3`, `ncdu`, `htop`, `btop`, `tree`, `fd`,
  `rg`, `file`, `less`
- **Shell:** `bash`, `tmux`, `git`, `nano`, `vim`, `python3`

`7z` can't open RAR archives. Use `unrar` for those.

### Environment variables

| variable | default | what it does |
|---|---|---|
| `RTORRENT_RPC_URL` | unset | rTorrent's XML-RPC address for `rtcontrol` and `rtxmlrpc`, for example `http://rtorrent:8000/RPC2` |
| `UMASK` | unset | permissions for new files in a login shell; `002` makes them group-writable |
| `TZ` | `UTC` | time zone, for example `Europe/Paris` |

### Layout

| path | what it is |
|---|---|
| `/data` | your downloads and media |
| `/home/toolbox` | `HOME`: shell history, tool config, SSH keys |
| `/opt/pyrosimple/config.example.toml` | a starting point for pyrosimple's config |

The image runs as any uid:gid and only writes to `/data`, `/home/toolbox` and
`/tmp`, so `--read-only` works. `ssh` and the other OpenSSH tools work as any
uid too.

## More

- [How the image works](docs/design.md): the tool list, pyrosimple, OpenSSH as
  any uid and the build
- [Pins, building and testing](docs/building.md)
- [Third-party and licences](docs/licences.md)

## Licence

The image includes Alpine packages and tools with their own licences,
including RARLAB's freeware unrar. See [the full list](docs/licences.md).
