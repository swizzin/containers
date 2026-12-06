# Deluge

Deluge 2.2.0, headless: `deluged`, the BitTorrent daemon, and `deluge-web`, the
browser interface, from one image. The GTK client and its dependencies are not
in it. Deluge is two processes, so a pod runs this image twice, with the same
`/config` and a shared network namespace.

Two images are built from the one Dockerfile, one per libtorrent line: 2.1.3
(the default) and 1.2.20. Both build the libtorrent Python bindings from
source; there is no wheel for either line on this interpreter.

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the chosen entry point is
started directly; there is no s6, no gosu and no shell entrypoint.

## Tags

| tag | what it is |
|---|---|
| `2.2.0` | moving: the latest build of this release on the default line, libtorrent 2.1.3 |
| `2.2` | moving: the latest build of this minor, patch releases included |
| `latest` | rolling: the latest build, any release |
| `2.2.0-lt2.1.3` | moving: the latest build of this release on libtorrent 2.1.3 |
| `2.2.0-lt1.2.20` | moving: the latest build of this release on libtorrent 1.2.20 |
| `sha-<12>` | immutable: this commit's default build (`-lt2.1.3`) |
| `sha-<12>-lt2.1.3`, `sha-<12>-lt1.2.20` | immutable: this commit's build on that line |

The per-arch images are `<tag>-amd64` and `<tag>-arm64`, the manifests' inputs
and not for pinning. Pull the app with
`docker pull ghcr.io/swizzin/deluge:2.2.0`, or pin a line with
`docker pull ghcr.io/swizzin/deluge:2.2.0-lt1.2.20`.

The default is the 2.1 line on purpose: Deluge's own CI runs against
libtorrent 2.1, and Deluge's alert thread has a `wait_for_alert` binding bug
([deluge#4004](https://github.com/deluge-torrent/deluge/issues/4004)) that
segfaults every 1.2 and 2.0 release; libtorrent 2.1 changed `wait_for_alert`
to return `bool` ([arvidn/libtorrent#8312](https://github.com/arvidn/libtorrent/pull/8312)),
which is what Deluge 2.2.0's `not None` check then simply never short-circuits.
The 1.2.20 image is offered for parity with qBittorrent's default variant, and
is the one that bug applies to; a pod that sees the daemon die under load
should move to the default line.

## Runtime contract

One image, two entry points, one `/config`:

| container | command |
|---|---|
| daemon | `/usr/local/bin/deluged -d -c /config` |
| web | `/usr/local/bin/deluge-web -d -c /config` |

`-d` is `--do-not-daemonize` (`deluge/argparserbase.py:356-363`): the process
does not fork, so PID 1 stays its parent. The image's default command is the
daemon; the chart's second container names the web entry point itself.

| item | value |
|---|---|
| user | `65534:65534` |
| config | `/config` (`auth`, `core.conf`, `web.conf`, `hostlist.conf`, `ssl/`, `state/`, `torrentfiles/`, `plugins/` and libtorrent's `*.state`) |
| `HOME` | `/config` |
| temp files | `/tmp` (`PYTHON_EGG_CACHE=/tmp/python-eggs`) |
| daemon RPC | `127.0.0.1:58846`, TLS, and only local clients while `allow_remote` is false |
| web UI | `0.0.0.0:8112`, or `interface`/`port` in `web.conf` |
| JSON API | `POST /json` on the web port |
| health URL | `GET /` → `200` once the web server is up |
| entry points | `/usr/local/bin/deluged`, `/usr/local/bin/deluge-web` |

Nothing is written outside `/config` and `/tmp`: the daemon's config, auth
file, TLS keys, plugin state, torrent files and libtorrent state all go under
the directory `-c` names, and `HOME` keeps a dependency's cache there too. The
image's smoke test runs both containers read-only as uid 12345 and proves it.

The daemon binds the RPC socket to `localhost` unless `allow_remote` is set
(`deluge/core/rpcserver.py:408-412`), and its default config does not set it
(`deluge/core/preferencesmanager.py:42`). The web container therefore must
share the daemon's network namespace — the chart puts both in one pod — and
nothing outside the pod can reach port 58846.

### A first start: the web UI and the daemon

A fresh `/config` is not connected to its own daemon until one key in
`web.conf` names it. The pieces, from the pinned source:

- `deluged` creates `auth` on its first start, with a generated localclient
  password: `localclient:<password>:10`
  (`deluge/core/authmanager.py:209-213`, `deluge/common.py:1250-1273`).
- `deluge-web` builds `hostlist.conf` with one localhost entry, taking the
  username and password from that `auth` line
  (`deluge/ui/hostlist.py:25-28`, `deluge/common.py:1275-1305`).
- It connects at startup only when `web.conf`'s `default_daemon` names a host
  id from `hostlist.conf` (`deluge/ui/web/json_api.py:414-420`). The default is
  empty (`deluge/ui/web/server.py:38`), so a fresh instance lists the daemon
  but waits for a person to press *Connect*.

To come up connected, the chart writes the daemon's credentials itself before
either process starts, and points `default_daemon` at the host id it chose.
The two files are two concatenated JSON objects — a version and the settings,
`deluge/config.py:450-490`:

```json
# /config/auth
localclient:<rpc-password>:10
```

```json
# /config/hostlist.conf
{"format": 1, "file": 3}
{"hosts": [["localclient", "127.0.0.1", 58846, "localclient", "<rpc-password>"]]}
```

```json
# /config/web.conf
{"format": 1, "file": 2}
{"default_daemon": "localclient"}
```

A partial settings object is enough: every key it omits keeps its default
(`deluge/config.py:140-149`). The host id is any unique string; the username
and password must match the `auth` file's localclient line. Starting the
daemon first and letting it write `auth`, then writing `hostlist.conf` and
`web.conf` from that line, is the other way to the same state. Starting both
at once with neither file present races two generated passwords.

### The web password

`deluge-web` stores no password, only a salt and the SHA-1 of salt + password
(`deluge/ui/web/auth.py:123-131`). The defaults in `web.conf`
(`deluge/ui/web/server.py:40-41`) are the hash of `deluge`, which is what the
first page recommends changing. The chart writes its own pair:

```sh
salt=$(python -c 'import secrets; print(secrets.token_hex(20))')
hash=$(python -c 'import hashlib,sys; print(hashlib.sha1(sys.argv[1].encode()+sys.argv[2].encode()).hexdigest())' "$salt" "$password")
```

and puts `pwd_salt` and `pwd_sha1` into `web.conf`. A client logs in with
`POST /json`, `{"method": "auth.login", "params": ["<password>"], "id": 1}`;
the username is not used for the web session. The same password gates every
`/json` method.

### Behind a proxy under a path

There are two switches and they answer two different proxies:

- `base` in `web.conf` (default `/`, `deluge/ui/web/server.py:53`) or
  `deluge-web --base /deluge` (`deluge/ui/web/web.py:52-57`, applied at
  `deluge/ui/web/server.py:722`). The web UI builds its links, its assets and
  its session cookie path under this base, and it also accepts requests that
  still carry the first path segment: `getChildWithDefault` treats the first
  request whose path equals `base.strip('/')` as the root
  (`deluge/ui/web/server.py:616-626`). This is the one that works behind a
  proxy that does **not** strip the prefix, such as the Gateway forwarding
  `/deluge/...` unchanged.
- `X-Deluge-Base: /deluge` on each request. It overrides only the base used to
  build links and the cookie path (`deluge/ui/web/server.py:616-619`,
  `deluge/ui/web/auth.py:99-105`); the application itself still expects the
  stripped path. A proxy that **strips** the prefix can keep `base: /` and send
  this header, or set `base: /deluge` and strip, which also works because the
  app sees `/` and serves the root.

Set one, not both: a header whose prefix disagrees with `base` builds links the
app does not serve.

### The daemon's settings

`core.conf` is the daemon's config, and the chart sets what the data contract
needs; the values below are the defaults it moves:

| key | default | what the chart sets |
|---|---|---|
| `download_location` | `~/Downloads` (`deluge/core/preferencesmanager.py:46`) | `/data/downloads` |
| `torrentfiles_location` | the same (`:51`) | `/data/downloads` or a `.torrent` directory under it |
| `move_completed` / `move_completed_path` | off, `~/Downloads` (`:78-79`) | off; completed files are added in place |
| `listen_ports` | `[6881, 6891]` (`:47`) | the chart's peer range |
| `random_port` | `true` (`:49`) | `false` |
| `plugins_location` | `/config/plugins` (`:52`) | leave it |
| `allow_remote` | `false` (`:42`) | leave it: the web UI is in the same pod |

With `HOME=/config` the untouched defaults would write under `/config`, never
outside it; `download_location` must point at the data claim for downloads to
land in `/data/downloads/<category>`.

## Building and testing

The version lives in `metadata.yaml`, and each variant's build args do too. The
Dockerfile's default is the 2.1.3 line, so a hand build needs only the app
version; the 1.2.20 image is the same Dockerfile with its two args:

```sh
docker build --build-arg APP_VERSION=2.2.0 -t deluge:2.2.0 apps/deluge
docker build --build-arg APP_VERSION=2.2.0 \
  --build-arg LIBTORRENT_VERSION=1.2.20 \
  --build-arg LIBTORRENT_SHA256=ccbf8e8c21dc81635de95166b498922b4725f9725a23b2cfe2a6b2fead6fb9fc \
  -t deluge:2.2.0-lt1.2.20 apps/deluge
apps/deluge/test.sh deluge:2.2.0            # or the -lt1.2.20 tag
```

`test.sh` starts the daemon and the web UI as uid 12345, both with a read-only
root, tmpfs `/tmp` and one empty `/config` shared through
`--network container:<daemon>`, then checks the web page, the default password
over `/json`, `web.connect` to the local daemon, that the daemon reports the
libtorrent the image imports, that an added magnet appears and the alert thread
survives it with no traceback, the uid, PID 1, and that `/config` and `/tmp` are
the only trees either process wrote. It runs against both variants.

The build pins the PyPI sdist, the libtorrent tarball, the Boost tarball and
the Python base image by version and sha256/digest. Deluge's Python dependencies
resolve at build time within their declared ranges, except for two bounds the
pinned release needs: `setuptools<82`, because Deluge's plugin manager imports
`pkg_resources` at startup (`deluge/pluginmanagerbase.py:16`) and setuptools
82.0.0 removed it, and `pyopenssl<26.3`, because the daemon generates its RPC
TLS certificate with `OpenSSL.crypto.X509Req` (`deluge/crypto_utils.py:112`),
which pyOpenSSL 26.3.0 dropped. The image's digest records the set a build got.

### The libtorrent build

Both lines are compiled here rather than taken from a wheel because the wheels
are not the build this image wants: the qBittorrent image's default variant is
libtorrent 1.2.20, and 2.1 is what Deluge is tested against. The CMake build
compiles the C++ core statically into the Python extension module
(`-DBUILD_SHARED_LIBS=OFF`), so the runtime carries one `libtorrent*.so` and
links no libtorrent library of its own. Boost.Python is the module's one
non-base shared library; Debian bookworm's Boost is too old for Python 3.12,
so Boost is built from source too. The build fails if
`import libtorrent` does not report the `LIBTORRENT_VERSION` it was given, and
`test.sh` reads the same version back from the running daemon.

On the 2.1 line the build also asks CMake for ABI 1. libtorrent's CMake maps
its `deprecated-functions` option to ABI 2 while its b2 build and its published
Python wheels map the same option to ABI 1 (`CMakeLists.txt:745`,
`Jamfile:703`); under ABI 2 the deprecated settings are registered with empty
names, and Deluge 2.2.0 sets `ignore_resume_timestamps` at startup
(`deluge/core/core.py:120`) and exits. The one-line `sed` that selects ABI 1 is
in the builder, beside the reason. The 1.2 line has no such switch.

A compiled-defaults patch would be applied here, in this image's builder, the
way `apps/qbittorrent/patches/libtorrent/1.2.20/` is applied to qBittorrent's
build. This image has no profile axis and applies none.

## Licence

Deluge is GPL-3.0-or-later, so this image is too
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). It also redistributes
libtorrent (BSD-3-Clause) and Boost.Python (BSL-1.0), each built from the
release named in this directory's Dockerfile. The corresponding source is the
Deluge release in the image's version label, the libtorrent and Boost tarballs
pinned by version and sha256 in the Dockerfile, and the build steps there.
