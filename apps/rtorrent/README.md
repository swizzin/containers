# rTorrent

rTorrent 0.16.29 on rakshasa's libtorrent 0.16.29, built from source on Alpine
and run headless as tini's child. The web tier is the separate
[`ghcr.io/swizzin/rutorrent`](../rutorrent/README.md) image; this one is only the
daemon, its PHP CLI, and the libraries the two link.

## Tags

| tag pattern | example | moves? | what it is |
|---|---|---|---|
| `<version>` | `0.16.29` | yes | the latest build of this rTorrent release |
| `<minor>` | `0.16` | yes | the latest build of this minor, patch releases included |
| `latest` | `latest` | yes | the latest build, any release |
| `sha-<12>` | `sha-0123456789ab` | no | this commit's multi-arch manifest (amd64 + arm64) |

The per-arch images are `<version>-amd64` and `<version>-arm64`, the manifest's
inputs and not for pinning.

Variants: none.

Pin by digest, or by a minor tag to ride patch releases. s5n and Renovate pin
the digest.

## Running it

```sh
docker run -d --name rtorrent \
  --read-only --tmpfs /tmp --user 65534:65534 \
  -v /srv/rtorrent/config:/config \
  -v /srv/rtorrent/data:/data \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent \
  -v /srv/rutorrent:/srv/rutorrent:ro \
  -p 51413:51413/tcp -p 51413:51413/udp \
  ghcr.io/swizzin/rtorrent:0.16.29
```

| item | value |
|---|---|
| user | `65534:65534`; runs as any uid:gid |
| entrypoint | `/sbin/tini -- /usr/local/bin/rtorrent` |
| command | `-n -o import=/app/rtorrent.rc.example` (the chart imports its own rc) |
| config | `/config` (`sessions/`, and whatever the rc adds) |
| data | `/data/downloads/<category>` |
| sockets | `/run/rtorrent/rpc.sock` (SCGI) |
| peer port | `51413/tcp` and `51413/udp` (the rc's `network.listen.port.range.set`) |
| web port | none; the HTTP side is the rutorrent and nginx containers |
| health | XML-RPC `system.client_version` over `/run/rtorrent/rpc.sock` |
| path prefix | none; there is no HTTP server in this image |

The pod mounts an emptyDir at `/run/rtorrent` and the shared data claim at
`/data`; this image writes neither itself. Everything it writes lives under
`/config`, `/tmp` or the socket directory:

| path | what |
|---|---|
| `/config/sessions/` | one `.rtorrent` file per torrent, `rtorrent.lock`, `rtorrent.dht_cache` |
| `/run/rtorrent/rpc.sock` | the SCGI socket, mode `0660` |
| `/tmp` | scratch; the image needs the tmpfs |

The session directory must exist before rTorrent starts: rTorrent does not
create it. The example rc creates it with `execute.nothrow = mkdir,...`.

The container needs the rutorrent container's shared tree at `/srv/rutorrent`:
ruTorrent's rtorrent-side plugins (autotools, ratio, scheduler, retrackers,
`_task`) install event handlers that run `php` on scripts in that tree, and the
handlers name `/srv/rutorrent/...` because that is where PHP first loaded them.
`php` is at `/usr/local/bin/php` in this image as it is in the web image.

## Configuration

The image's default command imports `/app/rtorrent.rc.example`, which is also
what `test.sh` runs. The chart writes one rc per instance and imports that
instead. These keys matter:

```ini
# Headless: the image is built --without-ncurses, so the display is a stub, and
# daemon mode keeps the process in the foreground. It is not a fork.
system.daemon.set = true

# SCGI on the pod's socket, never a TCP port. 0660 is the pod's group.
network.scgi.open_local = /run/rtorrent/rpc.sock
execute.nothrow = chmod,0660,/run/rtorrent/rpc.sock

# The session directory must exist (see above).
session.path.set = /config/sessions

# The data contract's default directory.
directory.default.set = /data/downloads/<category>

# The port the pod exposes. The canonical 0.16 names; network.port_range and
# network.port_random are deprecated aliases that 0.16.18 removed from a build
# launched without -D.
network.listen.port.range.set = 51413-51413
network.listen.port.random.set = no
```

`execute.nothrow.bg` works as it does in any rTorrent, which is what ruTorrent's
`_task`, autotools, ratio and scheduler plugins use to run `php`. Nothing needs
to be set for them beyond PHP being on `PATH`; the image puts it at
`/usr/local/bin/php`.

A log group is optional: `log.open_file = "rtorrent", /proc/self/fd/1` and
`log.add_output = "errors", "rtorrent"` send rTorrent's errors to the
container's log, which the example rc does.

## Design notes

### One binary, one library, one tree

rTorrent is launched with `-n` and `system.daemon.set = true`: without ncurses
the display is a stub, and daemon mode keeps the process in the foreground so
tini's child stays rTorrent. The build is `--without-ncurses` and its XML-RPC is
the tinyxml2 copy rTorrent carries (`--with-xmlrpc-tinyxml2`), so there is no
xmlrpc-c.

libtorrent is installed as a shared library rather than linked into the binary:
that is how its build is configured upstream (static is disabled), and copying
one `.so` into the runtime stage keeps the rTorrent binary small.

### Why PHP is in this image

The web tier's tools are not here, but ruTorrent's rtorrent-side plugins make
rTorrent run `php` on ruTorrent's own scripts (autotools' label/move/check,
ratio's update, scheduler's update, retrackers' update, `_task`'s notify). A
second PHP of another version in the rtorrent container would be a second PHP
for the same files, so this image carries Alpine's PHP 8.4 CLI with the
extensions those scripts load: `mbstring` for UTF-8 handling, and `posix` for
the task runner's fallback. The scripts themselves are in the web image's tree,
which the chart mounts at `/srv/rutorrent` in both containers.

### DNS

rakshasa's libtorrent 0.16 has no c-ares configure option; it carries UDNS
(`src/net/udns`, built in unconditionally at this tag) for DHT and UDP-tracker
resolution. HTTP tracker announces go through libcurl, so the image builds
libcurl against c-ares (`--enable-ares`, c-ares 1.34.9). Both DNS paths are
therefore asynchronous, and HTTP/2, brotli and zstd stay on.

### Allocator

rTorrent links **mimalloc v3.7.1** as an object file, built with the daemon's
`-O2 -flto` flags and placed first on its link line, so the executable's
`malloc` is mimalloc for the whole process, libtorrent's allocations included
(`MI_BUILD_OBJECT=ON`, `MI_OVERRIDE=ON`, `MI_LIBC_MUSL=ON`, `MI_SECURE=OFF`,
`MI_STATS=OFF`, `MI_PROFILE=OFF`, `MI_DEBUG=OFF`, a Release build).
`MI_NO_OPT_ARCH=ON` keeps mimalloc's own `-march=armv8.1-a` out of an armv8-a
image. It is the same pin as qBittorrent's, and one Renovate group moves both.

`test.sh` starts rTorrent with `MIMALLOC_VERBOSE=1` and checks the
`mimalloc: process init` line, next to a `strings` check that the binary carries
it.

### 0.16's RPC renames

rTorrent 0.16 renames RPC commands every few releases, and a name the pinned
ruTorrent does not remap is a `Method '...' not defined` fault. The example rc
and the chart's rc use only canonical 0.16 names. The ones easy to get wrong:
`network.listen.port.range.set` (not `network.port_range.set`),
`network.listen.port.random.set`, `d.multicall` (not `d.multicall2`),
`schedule.remove` (not `schedule_remove2`), `execute.nothrow` (not `execute2`),
and `group.seeding.ratio.*` (not `group2.seeding.*`).

rTorrent is never launched with `-D`. Deprecated aliases are gated behind it,
and on 0.16.18 `-D` itself aborts at startup. The compatibility gate is the
rutorrent image's `test.sh`, which runs the settings panel's getter batch, a
`d.multicall` listing and a ratio-group set against this daemon, and fails on
any XML-RPC fault in either log.

### Older rTorrent releases

The build takes `RTORRENT_VERSION` and `LIBTORRENT_VERSION` separately so an
older pair can be backfilled; only the latest pair is built now. swizzin's build
of the older tags applies patches this image does not carry, and a backfill
would need them, checked against the tag:

| patch | version(s) it is for | what it fixes |
|---|---|---|
| `lockfile-fix` | 0.9.6–0.9.8 | the session lock file |
| `xmlrpc-fix`, `xmlrpc-logic-fix` | 0.9.6–0.9.8 (xmlrpc-c path) | the old xmlrpc-c backend |
| `scgi-fix`, `1310-scgi-fix` | 0.9.8, 0.10.0 | the SCGI listener |
| `session-file-fix` | 0.9.6–0.9.8 | session `.torrent` writes |
| `rtorrent-ml-fixes-0.9.8` | 0.9.8 only | memory leaks |
| `rtorrent-0.9.6` | 0.9.6 only | building it at all |
| `throttle-fix-0.13.6`, `throttle-fix-0.13.7-8` | libtorrent 0.13.6, 0.13.7/8 | throttling |
| `openssl`, `bencode`, `cppunit` (libtorrent) | libtorrent 0.13.6 (openssl also 0.13.7) | building it at all |
| `libtorrent-0.15.3-resume-fix` | libtorrent 0.15.3 | resume data (two upstream commits) |

From 0.15.1 on, swizzin builds the tags unpatched with tinyxml2 XML-RPC, and
that is the shape this image follows. `--enable-aligned` was in swizzin's
libtorrent configure for the 0.15/early 0.16 era; rakshasa removed the option
during 0.16.x (it is absent at 0.16.29), so this build does not pass it.

### References

The process model and some rc defaults were informed by
[crazy-max/docker-rtorrent-rutorrent](https://github.com/crazy-max/docker-rtorrent-rutorrent)
(MIT) and by swizzin's own rTorrent build. No file from either is included in
this image; everything here is written for this repository.

## Pins and updating

| pin | where | who bumps it | what a bump needs by hand |
|---|---|---|---|
| rTorrent + libtorrent | `RTORRENT_VERSION`, `LIBTORRENT_VERSION`, both sha256s | Renovate (one pull request, with the tests) | the two sha256s, read from the release; `metadata.yaml`'s version |
| c-ares | `CARES_VERSION` / `CARES_SHA256` | Renovate | the sha256 |
| curl | `CURL_VERSION` / `CURL_SHA256` | Renovate (from `curlimages/curl`) | the sha256 |
| mimalloc | `MIMALLOC_TAG` / `MIMALLOC_SHA256` | Renovate, one group with qBittorrent | the sha256 |
| Alpine base | `ALPINE_IMAGE` digest | Renovate, digest only | nothing |
| rtorrent image in the rutorrent test | `rtorrent_image` in `apps/rutorrent/test.sh` | Renovate's docker datasource, after a release | the digest, when the tag is replaced |

`RTORRENT_VERSION` and `LIBTORRENT_VERSION` are the same release pair today; the
rTorrent release publishes both tarballs at one version, so a bump is one
version and two sha256s. Renovate writes the versions and the metadata version;
the sha256s are replaced by hand, and the `ADD --checksum` refuses the new
files until they are.

## Third-party and licences

| component | source | licence |
|---|---|---|
| rTorrent | [rakshasa/rtorrent](https://github.com/rakshasa/rtorrent) | GPL-2.0-or-later |
| libtorrent | [rakshasa/rtorrent](https://github.com/rakshasa/rtorrent) | GPL-2.0-or-later |
| c-ares | [c-ares/c-ares](https://github.com/c-ares/c-ares) | MIT |
| curl | [curl.se](https://curl.se) | curl licence |
| mimalloc | [microsoft/mimalloc](https://github.com/microsoft/mimalloc) | MIT |
| PHP 8.4, tini, Alpine | Alpine 3.24 packages | see each package |

The image is GPL-2.0-or-later
(`org.opencontainers.image.licenses=GPL-2.0-or-later`). Its corresponding source
is the rTorrent release pair named in the image's version label, plus the pins
in this directory's Dockerfile.

## Building and testing

```sh
docker build --build-arg APP_VERSION=0.16.29 -t rtorrent apps/rtorrent
apps/rtorrent/test.sh rtorrent
```

`test.sh` runs the image as an arbitrary non-root uid with a read-only root
filesystem, an empty `/config` and an empty socket directory, then asks
`system.client_version` over the SCGI socket and checks the allocator, PHP and
the filesystem rules. The image is about 45 MB on amd64.
