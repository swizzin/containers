# Toolbox

The command-line tools a person wants at a shell on a seedbox: torrent creation
and rTorrent control, media inspection and conversion, archives, transfer, and
the usual helpers for looking at files. It is not a service: there is no port,
no daemon and no configuration file the image needs.

## Tags

| tag pattern | example | moves? | what it is |
|---|---|---|---|
| `<version>` | `1.0.0` | yes, every build of this tool set | the versioned tag |
| `<minor>` | `1.0` | yes, every build of this minor | patch releases and rebuilds included |
| `latest` | `latest` | yes, every build | the latest tool set |
| `sha-<12>` | `sha-0123456789ab` | no, immutable | this commit's multi-arch manifest |
| `<version>-<arch>` | `1.0.0-amd64` | yes | a manifest input, not for pinning |

### Variants

| variant | suffix | what differs | when to pick it |
|---|---|---|---|
| none | — | one image carries every tag | the only choice |

The version is the image's own: the tool set is what a release is, so it moves
by hand when the set does, while Renovate moves each tool's own pin. Pin by
digest (`@sha256:…`) when the image itself has to stay put; to ride patch
releases, follow `<minor>`.

## Running it

```sh
docker run --rm -it \
  --read-only --tmpfs /tmp \
  --user 1000:1000 \
  -v /srv/seedbox:/data \
  ghcr.io/swizzin/toolbox:1.0.0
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
  ghcr.io/swizzin/toolbox:1.0.0 rtcontrol -o name list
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

- **Torrents** — `mkbrr` 1.30.0 (the release's static Go binary), `rtcontrol`,
  `rtxmlrpc`, `mktor`, `chtor`, `lstor` and `pyroadmin` from pyrosimple 2.14.2
  (PyPI, in a venv under `/opt/pyrosimple`), `par2` 1.5.0 (par2cmdline-turbo,
  built from its release source: Alpine's `par2cmdline` is single-threaded),
  `unrar` 7.23 (`ghcr.io/linuxserver/unrar`, the same digest as the qBittorrent
  image's)
- **Media** — `mediainfo`, `ffmpeg`, `ffprobe`, `mkvmerge`, `mkvextract`,
  `mkvinfo`, `mkvpropedit` (mkvtoolnix), `sox`, `flac`, `metaflac`, `magick`
  (ImageMagick 7)
- **Archives** — `7z`, `unzip`, `zstd`, `xz`, and the `par2` above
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

Alpine's `7zz` is built without the RAR codec, so `7z` reads 7z, zip and tar
archives only; `unrar` is the RAR tool here. It lists and extracts every RAR
version, which is what the image ships it for.

### par2's timestamps

par2cmdline-turbo's release tarball has generated autotools files older than its
`configure.ac`, so make would try to run `aclocal`/`autoheader`; the build gives
every extracted file one timestamp in the past instead, which keeps make from
regenerating files that are already complete.

### Process model

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the default command is a login
shell; there is no s6, no gosu and nothing that changes an owner at startup.

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| the image's version | `metadata.yaml` | by hand, when the tool set changes |
| Alpine base | `ALPINE_IMAGE` by digest | Renovate |
| `unrar` | `UNRAR_IMAGE` by tag and digest | Renovate, grouped with every other image's |
| mkbrr | version and two per-arch sha256 values | Renovate moves the version; the checksums are replaced by hand |
| par2cmdline-turbo | version and sha256 | Renovate moves the version; the checksum is replaced by hand |
| pyrosimple | `PYROSIMPLE_VERSION` | Renovate |
| Alpine packages | resolved at build time | nobody: the image digest records the set |

The version lives in `metadata.yaml`; the generic workflows read it there and
pass it as `APP_VERSION`. The Dockerfile does not default it, so a hand build
passes it too:

```sh
docker build --build-arg APP_VERSION=1.0.0 -t toolbox:1.0.0 apps/toolbox
apps/toolbox/test.sh toolbox:1.0.0
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp`, an
empty `$HOME` and the two fixture archives under `testdata/` bind-mounted, then
checks that each tool answers its version (the whole `toolbox-help` list, with
`ssh -V` and par2's own banner standing in where a tool has no `--version`),
that mkbrr creates a torrent and inspects it, that 7z, unzip and unrar list a
fixture, that par2 builds and verifies a recovery set, that `ssh-keygen` works
as the arbitrary uid, that `rtcontrol` takes its URL from `RTORRENT_RPC_URL`,
that a login shell shows the tool list while a command run through one does not,
and that nothing outside `/data`, `$HOME` and `/tmp` can be written.

The two fixtures are this repository's own: `fixture.zip` and `fixture.rar` each
hold one file with one line of text, so testing the archive tools redistributes
nothing third-party.

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| mkbrr | GPL-2.0 | the release's static binary |
| par2cmdline-turbo | GPL-2.0 | built from its release source |
| pyrosimple | GPL-3.0-or-later | PyPI |
| bash, sox, git and the rest | each Alpine package's own | the pinned Alpine branch |
| Python | PSF-2.0 | Alpine |
| unrar | RARLAB freeware (`LicenseRef-UnRAR`) | `ghcr.io/linuxserver/unrar` |

The Dockerfile, the wrappers and the help text in this directory are
Apache-2.0 (`LICENSE`). The image is not: it redistributes Alpine packages and
four tools of their own, each under its own licence. The Dockerfile pins every
version and source archive, so the image can be rebuilt from them.

**unrar** is RARLAB's freeware utility, whose licence permits exactly this:

> 3. The UnRAR utility may be freely distributed. It is allowed to distribute
> UnRAR inside of other software packages.

It is taken from `ghcr.io/linuxserver/unrar`, which builds it from RARLAB's
source, and the complete licence text is RARLAB's `license.txt` in that source.
