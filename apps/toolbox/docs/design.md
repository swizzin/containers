# How the image works

The running details, configuration and design notes. The short version is in the [README](../README.md).

## Running it

```sh
docker run --rm -it \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v /srv/seedbox:/data \
  ghcr.io/swizzin/toolbox:<version>
```

| item | value |
|---|---|
| user | `65534:65534`; any uid:gid works |
| home | `/home/toolbox` (`$HOME`); mount an empty directory over it |
| data | `/data`, the data claim: the box's downloads and media |
| temp files | `/tmp` (tmpfs) |
| port | none |
| health URL | none |
| path prefix | none: it is a shell, not an HTTP service |
| entrypoint | `/sbin/tini --` |
| command | `bash -l` |

The deploying tool starts it as a throwaway pod, mounts the data claim at
`/data` and a writable empty directory at `$HOME`, attaches a terminal, and
deletes the pod when the session ends (s5n's `box shell`). The image writes only
under `/data`, `$HOME` and `/tmp`; anything else is refused, because the root
filesystem is read-only.

A login shell prints the tool list (`toolbox-help`) once, on a terminal only, so
`box shell -- <command>` sees its command's own output and nothing else.

## Configuration

`rtcontrol` and `rtxmlrpc` take their connection from `RTORRENT_RPC_URL`, so a
session on a box whose chart sets it needs no setup:

```sh
docker run --rm -it --read-only --tmpfs /tmp \
  -e RTORRENT_RPC_URL=http://rtorrent:8000/RPC2 \
  ghcr.io/swizzin/toolbox:<version> rtcontrol -o name list
```

The chart sets that variable to the rTorrent container's `/RPC2` path. The URL
is pyrosimple's `SCGI_URL` setting; an explicit `PYRO_SCGI_URL` wins over it, and
every other setting lives in `$HOME/.config/pyrosimple/config.toml`, for which
`/opt/pyrosimple/config.example.toml` is a starting point.

`HOME` is the only configuration root the tools share: shell history, tmux,
git, pyrosimple's config and SSH's known hosts all live under it, and the
deploying tool mounts an empty directory there.

## Design notes

### What is in the image

Alpine packages, unless the line says otherwise:

- **Torrents** — `mkbrr` (the release's static Go binary), `rtcontrol`,
  `rtxmlrpc`, `mktor`, `chtor`, `lstor` and `pyroadmin` from pyrosimple
  (PyPI, in a venv under `/opt/pyrosimple`), `par2` (par2cmdline-turbo,
  built from its release source: Alpine's `par2cmdline` is single-threaded)
- **Media** — `mediainfo`, `ffmpeg`, `ffprobe`, `mkvmerge`, `mkvextract`,
  `mkvinfo`, `mkvpropedit` (mkvtoolnix), `sox`, `flac`, `metaflac`, `magick`
  (ImageMagick)
- **Archives** — `7z`, `unrar` (`ghcr.io/linuxserver/unrar`, the same digest as
  the qBittorrent image's), `unzip`, `zstd`, `xz`, and the `par2` above
- **Transfer** — `rclone`, `rsync`, `lftp`, `aria2c`, `curl`, `wget`, `ssh`,
  `scp`, `sftp`, `ssh-keygen`
- **Inspect** — `jq`, `yq`, `sqlite3`, `ncdu`, `htop`, `btop`, `tree`, `fd`,
  `rg`, `file`, `less`
- **Shell** — `bash`, `tmux`, `git`, `nano`, `vim`, `python3`

`toolbox-help` prints the same list, one line each, from inside the image.

### pyrosimple's venv

pyrosimple is installed in its own venv because a distribution package would
fight Alpine's Python. Each command is linked into `/usr/local/bin`, so a login
shell that resets `PATH` still finds it, and `rtcontrol`/`rtxmlrpc` are links to
the wrapper that sets `PYRO_SCGI_URL` from `RTORRENT_RPC_URL`.

The image patches pyrosimple's move actions so `rtcontrol --*-and-set` and the
`PathMover` job refuse a destination that resolves to the daemon's default
directory or one of its parents before stopping the torrent or moving files.
rTorrent 0.16.30 refuses `d.directory.set` on those paths; checking first leaves
the torrent and its files untouched.

### OpenSSH as any uid

OpenSSH's programs call `getpwuid` at startup and exit with `No user exists for
uid <n>` when `/etc/passwd` has no entry for the user they run as. The image is
run as the seedbox's own uid, which no image can know in advance, so `ssh`,
`scp`, `sftp` and `ssh-keygen` are small wrappers: on first use they write a
passwd entry for the running uid under `${TMPDIR:-/tmp}/.toolbox-nss` and hand it
to libnss_wrapper, then exec the stock OpenSSH program. Nothing else in the image
is affected, and `rsync -e ssh` and lftp's sftp transport find the same wrapper
through `PATH`.

### 7-Zip and RAR

Alpine's `7zz` is built without the RAR codec, so `7z` can't open RAR archives.
`unrar` is the RAR tool here. It lists and extracts every RAR version.

`rar`, which creates RAR archives, isn't included. It is RARLAB's paid archiver,
a time-limited trial without a licence, while `unrar` is free to use and
redistribute. A seedbox extracts RAR archives far more often than it makes them,
and `7z` (7z, zip and tar), `zstd` and `xz` cover making archives.

### par2's timestamps

par2cmdline-turbo's release tarball has generated autotools files older than its
`configure.ac`, so make would try to run `aclocal`/`autoheader`; the build gives
every extracted file one timestamp in the past instead, which keeps make from
regenerating files that are already complete.

### Process model

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the default command is a login
shell; there is no s6, no gosu and nothing that changes an owner at startup.
