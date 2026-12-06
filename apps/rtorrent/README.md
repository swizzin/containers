# rTorrent + ruTorrent

rTorrent 0.16.29 on rakshasa's libtorrent 0.16.29 (the release pair), with
ruTorrent 5.3.28 as the web interface. One Alpine image holds the daemon,
PHP-FPM and the ruTorrent tree; the chart runs it as two containers and serves
it with
[`nginxinc/nginx-unprivileged`](https://hub.docker.com/r/nginxinc/nginx-unprivileged)
as a third.

Two variants come from one Dockerfile: `slim` (the default, also published
under the plain tags) and `full`, which adds `ffmpeg` and `sox` for the
screenshots and spectrogram plugins. Both carry `mediainfo`.

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the app is started directly;
there is no s6, no gosu and no shell entrypoint. The two socket directories are
emptyDir mounts in the pod.

One image rather than two because ruTorrent's rTorrent-side plugins (autotools,
ratio, scheduler, `_task`, create, …) make rTorrent run `php` on ruTorrent's
own scripts: the daemon needs the same PHP and the same tree as the web tier.
The web server is not in this image, because its configuration is the chart's.

## Tags

| tag | what it is |
|---|---|
| `5.3.28` | moving: the latest `slim` build of this ruTorrent release |
| `5.3` | moving: the latest `slim` build of this minor, patch releases included |
| `latest` | rolling: the latest `slim` build, any release |
| `sha-<12>` | immutable: this commit's `slim` build, a multi-arch manifest (amd64 + arm64) |
| `5.3.28-slim`, `5.3.28-full` | moving: this release's build of that variant |
| `sha-<12>-slim`, `sha-<12>-full` | immutable: this commit's build of that variant |

The per-arch images are `<version>[-<variant>]-amd64` and `…-arm64`, the
manifest's inputs and not for pinning. The version in a tag is ruTorrent's;
rTorrent's release pair is pinned in the Dockerfile and is the same for every
build of a tag. Pull the app with `docker pull ghcr.io/swizzin/rtorrent:5.3.28`,
or `…:5.3.28-full` for the media tooling.

## Runtime contract

```sh
docker network create seedbox

# rTorrent: the image's default command.
docker run -d --name rtorrent \
  --network seedbox \
  --read-only --tmpfs /tmp --user 65534:65534 \
  -v /srv/rtorrent/config:/config \
  -v /srv/rtorrent/data:/data \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent \
  -v /srv/rtorrent/run-php:/run/php \
  -p 51413:51413/tcp -p 51413:51413/udp \
  ghcr.io/swizzin/rtorrent:5.3.28

# PHP-FPM: the same image, a command override, the same mounts and uid.
docker run -d --name rtorrent-php \
  --network seedbox \
  --read-only --tmpfs /tmp --user 65534:65534 \
  -v /srv/rtorrent/config:/config \
  -v /srv/rtorrent/data:/data \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent \
  -v /srv/rtorrent/run-php:/run/php \
  --entrypoint /sbin/tini \
  ghcr.io/swizzin/rtorrent:5.3.28 \
  -- /usr/local/bin/php-fpm --nodaemonize

# The web tier (the chart's own container): it needs both socket directories.
docker run -d --name rtorrent-web \
  --network seedbox --read-only --tmpfs /tmp --user 101:65534 \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent \
  -v /srv/rtorrent/run-php:/run/php \
  ghcr.io/swizzin/rtorrent:5.3.28 ... # replaced by nginx in the chart
```

| item | value |
|---|---|
| user | `65534:65534` |
| rTorrent container | the default command (`tini -- rtorrent -n -o import=/app/rtorrent.rc.example`) |
| PHP-FPM container | `/sbin/tini -- /usr/local/bin/php-fpm --nodaemonize` |
| config | `/config` (`sessions/`, `rutorrent/`) |
| data | `/data/downloads/<category>` |
| sockets | `/run/rtorrent/rpc.sock` (SCGI), `/run/php/fpm.sock` (FastCGI) |
| peer port | `51413/tcp` and `51413/udp` (the rc's `network.port_range.set`) |
| web port | the chart's nginx container; this image listens on none |
| health | `GET /rutorrent/` → `200` through the web tier; the Arrs' `POST /RPC2` answers `system.client_version` |
| entrypoint | `/sbin/tini -- /usr/local/bin/rtorrent` |

All three containers share one uid:gid in the chart (`puid:pgid`), so the two
sockets at mode `0660`, the ruTorrent profile and the download tree are readable
and writable by every process that needs them. The chart mounts `/config` from
the instance's subPath and `/data` from the shared data claim, so every
container of every app sees the same tree.

The image's `/app` is read-only at runtime. Everything written lives under
`/config`, `/tmp` or `/run`:

| path | who writes it | what |
|---|---|---|
| `/config/sessions/` | rTorrent | one `.rtorrent` file per torrent, `rtorrent.lock`, `rtorrent.dht_cache` |
| `/config/rutorrent/share/settings/` | PHP | per-user settings (`*.dat` caches) |
| `/config/rutorrent/share/torrents/` | PHP | uploaded and fetched `.torrent` files |
| `/config/rutorrent/share/users/` | PHP | per-user directories (tracker credentials in `loginmgr`) |
| `/config/rutorrent/tmp/` | PHP | SCGI responses above 1 MiB, unpack staging |
| `/run/rtorrent/rpc.sock` | rTorrent | the SCGI socket |
| `/run/php/fpm.sock` | PHP-FPM | the FastCGI socket |
| `/tmp` | PHP | sessions, uploads, nginx's temp paths in the chart's container |

The session directory must exist before rTorrent starts: rTorrent does not
create it. The example rc creates it with `execute.nothrow = mkdir,...`; the
chart's own rc does the same, or `box` creates it when it writes the instance's
config.

## The rc the chart ships

The image's default command imports `/app/rtorrent.rc.example`, which is the
file `test.sh` runs. The chart writes its own rc per instance and overrides the
command with `-n -o import=/config/rtorrent.rc` (or a path inside the instance's
config directory). These keys matter:

```ini
# Headless: the image is built --without-ncurses and this keeps the process in
# the foreground. It is not a fork.
system.daemon.set = true

# SCGI on the pod's socket, never a TCP port. 0660 is the pod's group.
network.scgi.open_local = /run/rtorrent/rpc.sock
execute.nothrow = chmod,0660,/run/rtorrent/rpc.sock

# The session directory must exist (see above).
session.path.set = /config/sessions

# The data contract's default directory.
directory.default.set = /data/downloads/<category>

# The port the pod exposes. These are the canonical 0.16 names;
# network.port_range and network.port_random are deprecated aliases that
# 0.16.18 removed from a build launched without -D.
network.listen.port.range.set = 51413-51413
network.listen.port.random.set = no
```

`execute.nothrow.bg` works as it does in any rTorrent, which is what ruTorrent's
`_task`, autotools, ratio and scheduler plugins use to run `php` on their own
scripts. Nothing needs to be set for them beyond PHP being on `PATH`; the image
puts it at `/usr/local/bin/php` and names it in `conf/config.local.php`'s
`$pathToExternals`.

A log group is optional: `log.open_file = "rtorrent", /proc/self/fd/1` and
`log.add_output = "errors", "rtorrent"` send rTorrent's errors to the
container's log, which the example rc does.

## ruTorrent

The tree is at `/app/rutorrent` and never written. `conf/config.local.php`
(the file `conf/config.php` includes last, `conf/config.php:153`) points every
writable path at `/config` and the SCGI client at the Unix socket:

| setting | value | why |
|---|---|---|
| `$profilePath` (`conf/config.php:121`) | `/config/rutorrent/share` | settings, torrents, users |
| `$tempDirectory` (`conf/config.php:138`) | `/config/rutorrent/tmp` | SCGI responses, unpack staging |
| `$log_file` (`conf/config.php:69`) | `php://stderr` | the container's log; no file to create on an empty `/config` |
| `$scgi_host` / `$scgi_port` (`conf/config.php:77`) | `unix:///run/rtorrent/rpc.sock`, `0` | ruTorrent's documented Unix-socket form (`conf/config.php:84`) |
| `$topDirectory` (`conf/config.php:74`) | `/data/downloads` | the add-torrent and directory browsers |
| `$pathToExternals` (`conf/config.php:92`) | php, curl, gzip, mediainfo, unzip, pgrep; ffmpeg and sox in `-full` | what the bundled plugins run |

`RU_PUBLIC_URL` in the container's environment sets `$publicURL` for the feeds
plugin when a proxy rewrites the path; `config.local.php` reads it with
`getenv()` because php-fpm's `variables_order` need not contain `E`.

### A copy of the tree

The chart may serve ruTorrent from a copy of the tree: an init step copies
`/app/rutorrent` into an emptyDir (with `cp -a`, so symlinks are kept) and may
lay user plugins and themes on top, and the copy can be mounted at any path.
Nothing in the image's configuration names `/app`: the profile, temp directory,
sockets and data root are absolute paths outside the tree, and the GeoIP
database is found relative to its `conf.local.php`.

`conf/users` is a symlink to `/config/rutorrent/users`, so a user's
`plugins.ini` and per-user plugin configs live under `/config` and survive an
image update:

```
/config/rutorrent/users/<user>/plugins.ini
/config/rutorrent/users/<user>/plugins/<plugin>/conf.php
```

A user's `plugins.ini` replaces the image's `conf/plugins.ini` (it is parsed as
the whole file, not merged), so copy the image's file and edit it; a file with
one section and no `[default]` turns everything else on. The web tier must set
the box login's user in `REMOTE_USER` on the PHP requests; without it ruTorrent
uses the shared profile and the per-user files are not read.

### Under a path prefix

ruTorrent builds every link from the page's own location, so it is served under
a prefix as it is at the root. The smoke test serves it at `/rutorrent/` and
checks the index, `php/getsettings.php` and `php/getplugins.php` there. The two
directories its README says to hide stay hidden:

```nginx
location /rutorrent/ {
    try_files $uri $uri/ =404;
}
location ~ ^/rutorrent/(conf|share|tests)/ {
    deny all;
}
location ~ ^/rutorrent/.*\.php$ {
    include /etc/nginx/fastcgi_params;
    fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    fastcgi_pass unix:/run/php/fpm.sock;
}
```

The browser's XML-RPC goes through the `httprpc` plugin, enabled by default
and part of this image's contract: a path relative to the page,
`plugins/httprpc/action.php`, and PHP dials the daemon over
`/run/rtorrent/rpc.sock`. The UI never posts to `$XMLRPCMountPoint` (`/RPC2` at
the origin root, `js/common.js`); that route is the next section's, for the
Arrs.

## XML-RPC for the Arrs

The Arrs speak XML-RPC over HTTP. Point a Sonarr/Radarr "rTorrent" download
client at:

```
http://<host>:<port>/RPC2
```

and the web tier maps that path to the daemon's SCGI socket:

```nginx
location = /RPC2 {
    include /etc/nginx/scgi_params;
    scgi_pass unix:/run/rtorrent/rpc.sock;
}
```

That route is a command channel: rTorrent's XML-RPC includes `execute`,
`import` and `system.shutdown`, and the path is on the same origin as the web
interface. The chart restricts `/RPC2` to the apps that need it (a
NetworkPolicy or the web tier's own allow list) and never publishes it
unauthenticated; this image does not do that for you. rTorrent never listens on
a TCP port for SCGI: the rc only has `network.scgi.open_local`.

## Plugins

ruTorrent's bundled plugin set ships in the image. `conf/plugins.ini` turns on
only what a box wants without being configured, and leaves the rest available:

**on by default:** `diskspace` (free-space meter), `seedingtime` (Added/Finished
and seeding highlight), `uploadeta` (upload target and ETA columns), `trafic`
(per-tracker totals), `theme` (the theme picker), `httprpc` (the UI's RPC door,
below), `geoip`, `create` (mkbrr), and `_task` (the background-task
plumbing those plugins spawn work through).

**off, available:** everything else, including `autotools`, `ratio`,
`extratio`, `rss`, `unpack`, `throttle`, `scheduler`, `history`, `cookies`,
`loginmgr`, `check_port`, `trackerstatus`, `tracklabels`, `dump`, `datadir`,
`erasedata`, `filedrop`, `bulk_magnet`, `edit`, `_getdir`, `chunks`, `source`,
`feeds`, `data`, `mediainfo`, `screenshots`, `spectrogram`, `telegram`, `xmpp`,
`log_history`, `cpuload`, `lookat`, and the notification libraries. The
per-user toggles the Plugins tab writes live in
`<profile>/settings/plugins.dat`, so a user's choice survives an image update.

Two are off for a reason worth stating:

- **`throttle`**: while it is enabled, `obtain()` runs on every page load and
  rewrites an *unlimited* global rate (`0`) to 327625 KiB/s, about 2.6 Gbit/s
  (`plugins/throttle/throttle.php:137-176`, `conf/config.php:89`). That is a
  cap a fast box feels. It is the only per-group upload cap, so turn it on when
  you want one and set the rates explicitly.
- **`ratio`**: it inserts eight persistent `rat_*` views on every box, whether
  or not a group is configured (`plugins/ratio/ratio.php:172-191`). The
  `seedingtime` and `uploadeta` columns cover the read-only use.

**`httprpc` is mandatory.** The browser posts XML-RPC to
`plugins/httprpc/action.php`, relative to the page, and PHP dials rTorrent over
`/run/rtorrent/rpc.sock` (`plugins/httprpc/init.js:1-2`). It never posts to
`/RPC2`, so the web tier's `/RPC2` route exists only for the Arrs and the chart
restricts it to them. Without `httprpc`, the UI would need nginx to pass raw
XML-RPC to the socket, which publishes rTorrent's whole command surface,
`execute` included.

None of the bundled plugins needs root or a TTY; the image has no terminal
system and no root at runtime.

### The programs the plugins call

`php` (cli, on rTorrent's `PATH`) is the important one: the rTorrent-side
plugins run `php` on ruTorrent's own scripts through `execute`. In both
variants: `curl`, `gzip`, `pgrep`, `mediainfo`, `unzip`, `7zip` and RARLAB's
`unrar` 7.23 (from `ghcr.io/linuxserver/unrar`, the same digest qBittorrent
uses), plus `mkbrr` 1.30.0, the create plugin's default torrent builder, and
`mktorrent` 1.1 as its documented fallback. Both are set in
`plugins/create/conf.local.php`; creation hashes with mkbrr rather than the
PHP fallback. The `-full` variant adds `ffmpeg` (screenshots)
and `sox` (spectrogram); the slim one leaves both out, and those two plugins
are off by default anyway.

ruTorrent itself has no mkbrr backend, so `patches/rutorrent-create-mkbrr.patch`
adds one: a `mkbrr.sh` wrapper with mktorrent's argument contract, the line
that makes the create action hand it a 2^n piece size, and the script's entry
in the plugin's allow-list (`plugin.info`). It is written to be sent upstream
(PR text in `patches/README.md`). mkbrr creates v1 torrents only; the create
plugin still uses its internal hybrid writer when the hybrid box is ticked
(`$useInternalHybrid` stays true).

DumpTorrent is not shipped: its `v1.7.0` tag carries no `LICENSE` file, so the
image does not redistribute it, and the `dump` plugin stays off. The `unpack`
plugin is off by default but complete: `unzip` handles zip and RARLAB's
`unrar` handles rar (`plugins/unpack/conf.local.php` names it). `7zip` is in
the image but the 5.3.28 `unpack` plugin only calls `unzip` and `unrar`, so 7z
archives are not unpacked by any bundled plugin.

The one third-party plugin is `fixdate` (MIT), shipped off; it restores the
Added/Created dates `seedingtime` needs when a session predates it.

| program | source | licence |
|---|---|---|
| `mkbrr` | [autobrr/mkbrr](https://github.com/autobrr/mkbrr) v1.30.0 | GPL-2.0-or-later |
| `mktorrent` | [pobrn/mktorrent](https://github.com/pobrn/mktorrent) v1.1 | GPL-2.0-or-later |
| `unrar` | `ghcr.io/linuxserver/unrar` (RARLAB 7.23) | freeware |

RARLAB's UnRAR is freeware: it may be used to handle RAR archives without
charge, but not to develop a RAR-compatible archiver or re-create the RAR
compression algorithm. This image only extracts RAR archives.

Not shipped, and not recommended as additions: `filemanager` (no licence, and
s5n already has FileBrowser) and `fileshare` (public share links, which behind
the box login reach nobody). User plugins the chart copies into the served
tree are the way to add either.

### Themes

The theme picker (`theme`) ships with ruTorrent's own themes plus four
third-party sets, pinned by version and archive sha256:

| theme (folder) | source | licence |
|---|---|---|
| `Dracula` | [dracula/rutorrent](https://github.com/dracula/rutorrent) v0.4.2 | MIT |
| `ModernUI`, `ModernUI-Light` | [blu3bird23/ruTorrent-ModernUI](https://github.com/blu3bird23/ruTorrent-ModernUI) 1.0.2 | GPL-3.0 |
| `Material3` | [sheriffmarley/ruTorrent-Material3](https://github.com/sheriffmarley/ruTorrent-Material3) v1.0.0 | GPL-3.0 |
| `club-QuickBox` | [QuickBox/club-QuickBox](https://github.com/QuickBox/club-QuickBox) v2.7.2 | Unlicense (public domain) |
| `fixdate` (plugin) | [noctuum/rutorrent-plugin-fixdate](https://github.com/noctuum/rutorrent-plugin-fixdate) v0.1.0 | MIT |

Each licence was read from the pinned archive's own `LICENSE` file. The theme
is chosen in Settings → Theme; `$defaultTheme` in `plugins/theme/conf.php` sets
the initial one.

### GeoIP

`geoip` reads a MaxMind-format database with its bundled reader. The image
bakes [DB-IP](https://db-ip.com) Lite **Country** at
`/app/rutorrent/plugins/geoip/data/dbip-country-lite.mmdb`, and
`plugins/geoip/conf.local.php` points `$geoip2CityDb` at it. Country is what
the flags and the country column show, and it is 8 MB instead of City's 122 MB.
The reader refuses `city()` on a Country database, so
`patches/rutorrent-geoip-country.patch` makes the plugin fall back to
`country()` and take a city name only when the record has one; peers get their
country flag, and the city column stays empty. DB-IP Lite is **CC BY 4.0**:
attribution to DB-IP is required wherever its data is shown, and this README is
that attribution. No MaxMind account or licence key is involved.

No ISP database is shipped: the plugin's `->isp()` call needs a commercial
GeoIP2-ISP database, and an ASN file (MaxMind's or DB-IP's) is refused by the
reader, so that column stays empty.

The database is pinned by month and sha256 (`DBIP_MONTH`, `DBIP_SHA256`). It
does not refresh itself: a newer month is a manual pin bump with the image's
other pins, because a URL meaning "latest" cannot be checksummed and Renovate
cannot compute a sha256.

## Allocator

rTorrent links **mimalloc v3.7.1** as an object file, built with the daemon's
`-O2 -flto` flags and placed first on its link line, so the executable's
`malloc` is mimalloc for the whole process, libtorrent's allocations included
(`MI_BUILD_OBJECT=ON`, `MI_OVERRIDE=ON`, `MI_LIBC_MUSL=ON`, `MI_SECURE=OFF`,
`MI_STATS=OFF`, `MI_PROFILE=OFF`, `MI_DEBUG=OFF`, a Release build). It is the
same pin as qBittorrent's, and one Renovate group moves both images.
`MI_NO_OPT_ARCH=ON` keeps mimalloc's own `-march=armv8.1-a` out of an armv8-a
image. PHP (FPM and CLI) is not linked with it.

`test.sh` starts rTorrent with `MIMALLOC_VERBOSE=1` and checks the
`mimalloc: process init` line, next to a `strings` check that the binary
carries it.

## DNS

rakshasa's libtorrent 0.16 has no c-ares configure option; it carries UDNS
(`src/net/udns`, built into `libtorrent` unconditionally at this tag) for DHT
and UDP-tracker resolution. HTTP tracker announces go through libcurl, so the
image builds libcurl against c-ares (`--enable-ares`, c-ares 1.34.9). Both DNS
paths are therefore asynchronous, and HTTP/2, brotli and zstd stay on. PHP's
curl extension, and Alpine's `curl` command, load the same `libcurl.so.4` from
`/usr/local/lib`, which musl's loader searches first.

## ruTorrent and rTorrent versions move together

ruTorrent publishes no support matrix; it reads `system.client_version` and
loads a method-remap table per rTorrent release: pre-0.9.0, 0.9.4, 0.10.2,
0.16.0, 0.16.16, 0.16.18 (`php/settings.php`, `php/methods-*.php`). rTorrent
0.16 renames RPC commands every few releases, and a name ruTorrent does not
remap is a `Method '...' not defined` fault that blanks the settings panel. So:

- rTorrent is never launched with `-D`. Deprecated aliases are gated behind it,
  and on 0.16.18 `-D` itself aborts at startup.
- The example rc and the chart's rc use only canonical 0.16 names. The ones
  easy to get wrong: `network.listen.port.range.set` (not
  `network.port_range.set`), `network.listen.port.random.set`,
  `d.multicall` (not `d.multicall2`), `schedule.remove` (not
  `schedule_remove2`), `execute.nothrow` (not `execute2`), and
  `group.seeding.ratio.*` (not `group2.seeding.*`).
- rTorrent and ruTorrent are bumped in one Renovate pull request (one group in
  `.github/renovate.json`), and `test.sh` is the compatibility gate: it runs
  the settings panel's own getter batch through ruTorrent's classes, a
  `d.multicall` listing, and a ratio-group set, and it fails on any XML-RPC
  fault in the answers and on any `Method '...' not defined` in either
  container's log.

The pinned ruTorrent 5.3.28 is the release that knows all of this: its remap
tables cover 0.16.16 and 0.16.18, it probes `system.sockets.available_alloc`
(0.16.21) only when the version has it, and its source names 0.16.29's
`*_edited` load commands. An older 5.x release does not know the 0.16.18 port
rename and is not a substitute.

## Older rTorrent releases

The build takes `RTORRENT_VERSION` and `LIBTORRENT_VERSION` separately so an
older pair can be backfilled; only the latest pair is built now. The pins in
the Dockerfile are the whole configuration for the current release pair.
swizzin's build of the older tags applies patches this image does not carry,
and a backfill would need them, checked against the tag:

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

## References

The process model, the choice of programs to build and some rc defaults were
informed by [crazy-max/docker-rtorrent-rutorrent](https://github.com/crazy-max/docker-rtorrent-rutorrent)
(MIT) and by swizzin's own rTorrent build. No file from either is included in
this image; everything here is written for this repository.

## Building and testing

The image's version is ruTorrent's, from `metadata.yaml`; the generic workflows
pass it as `APP_VERSION`, and the variant as `IMAGE_VARIANT` (the `variants:`
block names both). rTorrent's release pair has its own defaults:

```sh
docker build --build-arg APP_VERSION=5.3.28 -t rtorrent:slim apps/rtorrent
apps/rtorrent/test.sh rtorrent:slim

docker build --build-arg APP_VERSION=5.3.28 --build-arg IMAGE_VARIANT=full \
  -t rtorrent:full apps/rtorrent
apps/rtorrent/test.sh rtorrent:full
```

The images are **116 MB** (`slim`) and **256 MB** (`full`) on amd64, down
from a single 778 MB Debian image: Country GeoIP instead of City takes 114 MB
off, Alpine and the split into two variants take the rest, and mkbrr and
mimalloc add about 18 MB to each. Both are built on Alpine
3.24 (musl) for the build and the runtime; rTorrent 0.16 builds on musl without
a source change, and the only patch in this directory is the geoip one.

`test.sh` starts rTorrent and PHP-FPM from the image as uid 12345 with a
read-only root, tmpfs `/tmp`, an empty `/config` and empty socket directories,
and `nginx-unprivileged` (pinned by digest) serving the tree at `/rutorrent/`
with the routes above. It checks that `/RPC2` answers `system.client_version`
with the pinned rTorrent version, that PHP-FPM answers the same over the socket
ruTorrent uses, that the UI pages load under the prefix, that the settings
panel's getter batch, a `d.multicall` listing and a ratio-group set all answer
without an XML-RPC fault, that the `httprpc` endpoint and the geoip plugin
answer, that the extra themes are present, that `ffmpeg`/`sox` are in `-full`
and absent from `slim`, that neither container logged `Method '...' not
defined`, that `conf/` is not served, that the create plugin makes a torrent with mkbrr whose
piece length is the requested one, that `unrar` runs and the unpack plugin
finds it, that every process is uid 12345, that
both sockets are `0660`, and that nothing was written outside `/config` and
`/tmp`.

The build pins the rTorrent and libtorrent tarballs by version and sha256
(`RTORRENT_VERSION`, `RTORRENT_SHA256`, `LIBTORRENT_VERSION`,
`LIBTORRENT_SHA256`), c-ares and curl the same way, the ruTorrent tarball by
`APP_VERSION` and `RUTORRENT_SHA256`, mkbrr, mktorrent, mimalloc, the four
theme sets and fixdate by version and sha256, the DB-IP database by month and
sha256, and the Alpine, Go and unrar base images by digest. The unrar digest is
the same one qBittorrent pins, and the existing base-image Renovate rule moves
both Dockerfiles together. A release-pair bump is two
versions and three values; Renovate bumps the versions and the sha256s are
replaced by hand, the same as the qBittorrent image's pins.

## Licence

rTorrent and rakshasa's libtorrent are GPL-2.0-or-later, ruTorrent is
GPL-3.0-or-later, so this image is GPL-3.0-or-later
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). Its corresponding
source is the rTorrent release pair and the ruTorrent release named in the
image's version label, plus the pins in this directory's Dockerfile recorded
there by version and sha256.

The extras keep their own licences, recorded in the tables above: Dracula
(MIT), ModernUI (GPL-3.0), Material3 (GPL-3.0), club-QuickBox (Unlicense),
fixdate (MIT), mktorrent (GPL-2.0-or-later), mkbrr (GPL-2.0-or-later),
c-ares (MIT), mimalloc (MIT), curl (curl licence) and RARLAB's UnRAR
(freeware, from the linuxserver/unrar image). IP geolocation data is DB-IP Lite,
**CC BY 4.0**, attributed to [DB-IP](https://db-ip.com).
