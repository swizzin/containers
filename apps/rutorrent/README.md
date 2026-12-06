# ruTorrent

ruTorrent 5.3.28 with PHP-FPM 8.4 and the programs its plugins run, serving a
copy of its tree from a volume the pod mounts at `/srv/rutorrent`. The daemon
half of the pod is the separate [`ghcr.io/swizzin/rtorrent`](../rtorrent/README.md)
image; this one has no rTorrent in it.

## Tags

| tag pattern | example | moves? | what it is |
|---|---|---|---|
| `<version>` | `5.3.28` | yes | the latest `slim` build of this ruTorrent release |
| `<minor>` | `5.3` | yes | the latest `slim` build of this minor, patch releases included |
| `latest` | `latest` | yes | the latest `slim` build, any release |
| `sha-<12>` | `sha-0123456789ab` | no | this commit's `slim` multi-arch manifest (amd64 + arm64) |
| `<version>-<variant>` | `5.3.28-full` | yes | this release's build of that variant |
| `sha-<12>-<variant>` | `sha-0123456789ab-slim` | no | this commit's build of that variant |

The per-arch images are `<version>[-<variant>]-amd64` and `…-arm64`, the
manifest's inputs and not for pinning.

### Variants

| variant | suffix | what differs | when to pick it |
|---|---|---|---|
| `slim` | `-slim` (also the plain tags) | no `ffmpeg` and no `sox` | the default; screenshots and spectrogram stay off |
| `full` | `-full` | adds `ffmpeg` and `sox` | you want the screenshots (`ffmpeg`) or spectrogram (`sox`) plugins |

Both variants carry `mediainfo`.

Pin by digest, or by a minor tag to ride patch releases. s5n and Renovate pin
the digest. The rtorrent image this pod runs is pinned separately, in
`test.sh`; a release there is what fills in its digest.

## Running it

```sh
# Init: copy the image's tree into the shared volume, then the user's extras.
docker run --rm --read-only --tmpfs /tmp --user 65534:65534 \
  -v /srv/rtorrent/config:/config \
  -v /srv/rtorrent/srv:/srv/rutorrent \
  --entrypoint /usr/local/bin/rutorrent-tree \
  ghcr.io/swizzin/rutorrent:5.3.28 /srv/rutorrent

# PHP-FPM: the image's default process.
docker run -d --name rutorrent \
  --read-only --tmpfs /tmp --user 65534:65534 \
  -v /srv/rtorrent/config:/config \
  -v /srv/rtorrent/data:/data \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent \
  -v /srv/rtorrent/run-php:/run/php \
  -v /srv/rtorrent/srv:/srv/rutorrent:ro \
  ghcr.io/swizzin/rutorrent:5.3.28

# The web server is the chart's nginx container; it needs the tree and both
# socket directories, and the fixture in test.sh is its reference config.
docker run -d --name rutorrent-web \
  --read-only --tmpfs /tmp --user 101:65534 \
  -v /srv/rtorrent/srv:/srv:ro \
  -v /srv/rtorrent/run-rtorrent:/run/rtorrent:ro \
  -v /srv/rtorrent/run-php:/run/php:ro \
  nginxinc/nginx-unprivileged
```

| item | value |
|---|---|
| user | `65534:65534`; runs as any uid:gid |
| entrypoint | `/usr/local/bin/php-fpm --nodaemonize` |
| init command | `/usr/local/bin/rutorrent-tree /srv/rutorrent` |
| config | `/config` (`rutorrent/`) |
| data | `/data/downloads/<category>` (read by the plugins' pickers) |
| shared tree | `/srv/rutorrent` (the chart's emptyDir, populated by the init step) |
| sockets | `/run/php/fpm.sock` (FastCGI); rTorrent's `/run/rtorrent/rpc.sock` is read |
| web port | none; the chart's nginx container listens |
| health | `GET /rutorrent/` through the web tier answers `200` |
| path prefix | ruTorrent builds its links from the page's own location, so `/rutorrent/` works as it is |
| env | `RU_PUBLIC_URL` sets the feeds plugin's `$publicURL` when a proxy rewrites the path |

The chart runs an init container of this image to populate the emptyDir, then
this image as PHP-FPM and the rtorrent image as the daemon. All containers in
the pod share one uid:gid (`puid:pgid`), so the two sockets at mode `0660`, the
ruTorrent profile and the data tree are readable and writable by every process
that needs them.

Everything this image writes lives under `/config`, `/tmp`, `/run/php` or the
shared tree while the init step runs:

| path | what |
|---|---|
| `/config/rutorrent/share/settings/` | per-user settings (`*.dat` caches) |
| `/config/rutorrent/share/torrents/` | uploaded and fetched `.torrent` files |
| `/config/rutorrent/share/users/` | per-user directories (tracker credentials in `loginmgr`) |
| `/config/rutorrent/tmp/` | SCGI responses above 1 MiB, task staging |
| `/srv/rutorrent/` | the tree the init step copies (an emptyDir) |
| `/run/php/fpm.sock` | the FastCGI socket |
| `/tmp` | PHP sessions, uploads, and nginx's temp paths in the chart's container |

The image's `/app` is read-only at runtime.

## Configuration

### The shared tree

`rutorrent-tree <dest>` copies `/app/rutorrent` into `<dest>` with `cp -R`, so
the `conf/users` symlink survives, then overlays two directories from `/config`:

| source | goes to | what |
|---|---|---|
| `/config/rutorrent/plugins-extra/<name>/` | `<dest>/plugins/<name>/` | a user plugin directory |
| `/config/rutorrent/themes-extra/<name>/` | `<dest>/plugins/theme/themes/<name>/` | a user theme directory |

An entry replaces the image's directory of that name. The chart mounts the
emptyDir at `/srv/rutorrent` in both app containers, so PHP-FPM serves the copy
and rTorrent's event handlers run scripts from the same path.

Run the script as the pod's uid against a fresh or existing volume. It merges
rather than empties the destination, so a pod that restarts over a re-used
volume keeps files the image no longer ships; the chart gives the init step a
fresh emptyDir.

### ruTorrent

`conf/config.local.php` (the file `conf/config.php` includes last,
`conf/config.php:153`) points every writable path at `/config` and the SCGI
client at the Unix socket:

| setting | value | why |
|---|---|---|
| `$profilePath` (`conf/config.php:121`) | `/config/rutorrent/share` | settings, torrents, users |
| `$tempDirectory` (`conf/config.php:138`) | `/config/rutorrent/tmp` | SCGI responses, task staging |
| `$log_file` (`conf/config.php:69`) | `php://stderr` | the container's log; no file to create on an empty `/config` |
| `$scgi_host` / `$scgi_port` (`conf/config.php:77`) | `unix:///run/rtorrent/rpc.sock`, `0` | ruTorrent's documented Unix-socket form (`conf/config.php:84`) |
| `$topDirectory` (`conf/config.php:74`) | `/data/downloads` | the add-torrent and directory browsers |
| `$pathToExternals` (`conf/config.php:92`) | php, curl, gzip, mediainfo, unzip, pgrep; ffmpeg and sox in `-full` | what the bundled plugins run |

Nothing in the configuration names `/app`: the profile, temp directory, sockets
and data root are absolute paths outside the tree, and the GeoIP database is
found relative to its own `conf.local.php`.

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
checks the index, `php/getsettings.php` and `php/getplugins.php` there. The web
tier mounts the same volume at `/srv/rutorrent` and sets `root /srv;`, so the
page's own URLs stay under `/rutorrent/`. The two directories its README says to
hide stay hidden:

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

The browser's XML-RPC goes through the `httprpc` plugin, enabled by default:
a path relative to the page, `plugins/httprpc/action.php`, and PHP dials the
daemon over `/run/rtorrent/rpc.sock`. The UI never posts to `$XMLRPCMountPoint`
(`/RPC2` at the origin root, `js/common.js`); that route is for the Arrs.

### XML-RPC for the Arrs

The Arrs speak XML-RPC over HTTP. Point a Sonarr/Radarr "rTorrent" download
client at `http://<host>:<port>/RPC2` and the web tier maps that path to the
daemon's SCGI socket:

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

## Design notes

### The task runner runs in this container

ruTorrent's tasks — create, unpack, mediainfo, screenshots, spectrogram, dump —
used to run through rTorrent's `execute`, so the tools had to be in the daemon's
container. Here the tools are here and the daemon has none of them, so
`patches/rutorrent-task-run-as-web.patch` makes `rTask::start()` always set
`FLG_RUN_AS_WEB`: the task's `start.sh` runs from the PHP-FPM worker with
`exec()`, inside this container. `kill()` and `check()` read the flag back from
the task directory, so both work for a web task. The patch's README carries the
upstream-PR form: an option (`$runTasksAsWeb`), not a hard change.

### Plugins

ruTorrent's bundled plugin set ships in the image. `conf/plugins.ini` turns on
only what a box wants without being configured, and leaves the rest available:

**on by default:** `diskspace` (free-space meter), `seedingtime` (Added/Finished
and seeding highlight), `uploadeta` (upload target and ETA columns), `trafic`
(per-tracker totals), `theme` (the theme picker), `httprpc` (the UI's RPC door),
`geoip`, `create` (mkbrr), and `_task` (the background-task plumbing those
plugins spawn work through).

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
`/run/rtorrent/rpc.sock` (`plugins/httprpc/init.js:1-2`). Without it, the UI
would need nginx to pass raw XML-RPC to the socket, which publishes rTorrent's
whole command surface, `execute` included.

None of the bundled plugins needs root or a TTY; the image has no terminal
system and no root at runtime.

### The programs the plugins call

`php` (the same 8.4 as FPM) is the important one: in the daemon's container the
rtorrent-side plugins run it on this tree. Here, the create plugin's action and
its task run `mkbrr` (the default torrent builder), with `mktorrent` as the
documented fallback; both are set in `plugins/create/conf.local.php`. Also
installed: `curl`, `gzip`, `pgrep`, `mediainfo`, `unzip`, `7zip` and RARLAB's
`unrar` 7.23 (from `ghcr.io/linuxserver/unrar`, the same digest qBittorrent
uses). The `-full` variant adds `ffmpeg` (screenshots) and `sox` (spectrogram);
the slim one leaves both out, and those two plugins are off by default.

ruTorrent itself has no mkbrr backend, so
`patches/rutorrent-create-mkbrr.patch` adds one: a `mkbrr.sh` wrapper with
mktorrent's argument contract, the line that makes the create action hand it a
2^n piece size, and the script's entry in the plugin's allow-list
(`plugin.info`). It is written to be sent upstream (PR text in
`patches/README.md`). mkbrr creates v1 torrents only; the create plugin still
uses its internal hybrid writer when the hybrid box is ticked
(`$useInternalHybrid` stays true).

DumpTorrent is not shipped: its `v1.7.0` tag carries no `LICENSE` file, so the
image does not redistribute it, and the `dump` plugin stays off. The `unpack`
plugin is off by default but complete: `unzip` handles zip and RARLAB's `unrar`
handles rar (`plugins/unpack/conf.local.php` names it). `7zip` is in the image
but the 5.3.28 `unpack` plugin only calls `unzip` and `unrar`, so 7z archives
are not unpacked by any bundled plugin.

The one third-party plugin is `fixdate` (MIT), shipped off; it restores the
Added/Created dates `seedingtime` needs when a session predates it.

Not shipped, and not recommended as additions: `filemanager` (no licence, and
s5n already has FileBrowser) and `fileshare` (public share links, which behind
the box login reach nobody). The user-plugin overlay above is the way to add
either.

### Themes

The theme picker (`theme`) ships with ruTorrent's own themes plus four
third-party sets, pinned by version and archive sha256. Each licence was read
from the pinned archive's own `LICENSE` file. The theme is chosen in Settings →
Theme; `$defaultTheme` in `plugins/theme/conf.php` sets the initial one, and a
user theme in `themes-extra` shows up in the same picker.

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

### ruTorrent and rTorrent versions

ruTorrent publishes no support matrix; it reads `system.client_version` and
loads a method-remap table per rTorrent release: pre-0.9.0, 0.9.4, 0.10.2,
0.16.0, 0.16.16, 0.16.18 (`php/settings.php`, `php/methods-*.php`). rTorrent
0.16 renames RPC commands every few releases, and a name this ruTorrent does
not remap is a `Method '...' not defined` fault that blanks the settings panel.

The pinned 5.3.28 is the release that knows the pinned 0.16.29: its remap
tables cover 0.16.16 and 0.16.18, it probes `system.sockets.available_alloc`
(0.16.21) only when the version has it, and its source names 0.16.29's
`*_edited` load commands. An older 5.x release does not know the 0.16.18 port
rename and is not a substitute, which is why the two versions are grouped in
one Renovate pull request and the image's `test.sh` is the compatibility gate.
rTorrent is never launched with `-D` (see the rtorrent image's README).

## Pins and updating

| pin | where | who bumps it | what a bump needs by hand |
|---|---|---|---|
| ruTorrent | `metadata.yaml`'s `version` | Renovate, one group with rTorrent | the tarball's sha256 (`RUTORRENT_SHA256`) |
| mkbrr | `MKBRR_VERSION` / `MKBRR_SHA256` | Renovate | the sha256 |
| mktorrent | `MKTORRENT_VERSION` / `MKTORRENT_SHA256` | Renovate | the sha256 |
| themes and fixdate | `*_VERSION` / `*_SHA256` | Renovate, one group | each sha256 |
| DB-IP Lite | `DBIP_MONTH` / `DBIP_SHA256` | by hand, monthly | the new month's sha256 |
| unrar | `UNRAR_IMAGE` tag + digest | Renovate, one group with every image | read the binary's version first |
| Alpine, Go, unrar base images | the `*_IMAGE` digests | Renovate | nothing |
| rtorrent image the test runs | `rtorrent_image` in `test.sh` | Renovate's docker datasource | the digest, after a release |
| nginx test fixture | `nginx_image` in `test.sh` | Renovate | nothing |

The DB-IP month cannot be followed automatically: a URL that means "latest"
cannot be checksummed, and Renovate cannot compute a sha256.

## Third-party and licences

| component | source | licence |
|---|---|---|
| ruTorrent | [Novik/ruTorrent](https://github.com/Novik/ruTorrent) 5.3.28 | GPL-3.0-or-later |
| `Dracula` theme | [dracula/rutorrent](https://github.com/dracula/rutorrent) v0.4.2 | MIT |
| `ModernUI`, `ModernUI-Light` | [blu3bird23/ruTorrent-ModernUI](https://github.com/blu3bird23/ruTorrent-ModernUI) 1.0.2 | GPL-3.0 |
| `Material3` | [sheriffmarley/ruTorrent-Material3](https://github.com/sheriffmarley/ruTorrent-Material3) v1.0.0 | GPL-3.0 |
| `club-QuickBox` | [QuickBox/club-QuickBox](https://github.com/QuickBox/club-QuickBox) v2.7.2 | Unlicense (public domain) |
| `fixdate` plugin | [noctuum/rutorrent-plugin-fixdate](https://github.com/noctuum/rutorrent-plugin-fixdate) v0.1.0 | MIT |
| `mkbrr` | [autobrr/mkbrr](https://github.com/autobrr/mkbrr) v1.30.0 | GPL-2.0-or-later |
| `mktorrent` | [pobrn/mktorrent](https://github.com/pobrn/mktorrent) v1.1 | GPL-2.0-or-later |
| `unrar` | `ghcr.io/linuxserver/unrar` (RARLAB 7.23) | freeware |
| DB-IP Lite Country | [DB-IP](https://db-ip.com) | CC BY 4.0 |
| PHP 8.4, nginx fixture, Alpine | Alpine 3.24 packages | see each package |

RARLAB's UnRAR is freeware: it may be used to handle RAR archives without
charge, but not to develop a RAR-compatible archiver or re-create the RAR
compression algorithm. This image only extracts RAR archives.

ruTorrent is GPL-3.0-or-later, so this image is
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). Its corresponding source
is the release named in the image's version label, plus the pins in this
directory's Dockerfile.

## Building and testing

```sh
docker build --build-arg APP_VERSION=5.3.28 -t rutorrent:slim apps/rutorrent
apps/rutorrent/test.sh rutorrent:slim

docker build --build-arg APP_VERSION=5.3.28 --build-arg IMAGE_VARIANT=full \
  -t rutorrent:full apps/rutorrent
apps/rutorrent/test.sh rutorrent:full
```

`test.sh` runs the pod shape with docker: the init command copies the tree, an
rtorrent image (the pinned digest, or `RTORRENT_IMAGE` for a locally built one)
serves the daemon, this image runs PHP-FPM, and `nginx-unprivileged` serves the
copy at `/rutorrent/`. CI builds `apps/rtorrent` first and passes its tag,
because the published image does not carry a release until after the pull
request merges. The images are about 99 MB (`slim`) and 239 MB (`full`) on
amd64.
