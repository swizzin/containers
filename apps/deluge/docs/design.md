# How the image works

The running details, configuration and design notes. The short version is in the [README](../README.md).

## Running it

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
| user | `65534:65534`; any uid:gid works |
| config | `/config` (`auth`, `core.conf`, `web.conf`, `hostlist.conf`, `session-settings.json`, `ssl/`, `state/`, `torrentfiles/`, `plugins/` and libtorrent's `*.state`) |
| `HOME` | `/config` |
| temp files | `/tmp` (`PYTHON_EGG_CACHE=/tmp/python-eggs`) |
| allocator | `LD_PRELOAD=/usr/local/lib/libmimalloc.so` (mimalloc 3.7.1) |
| daemon RPC | `127.0.0.1:58846`, TLS, and only local clients while `allow_remote` is false |
| web UI | `0.0.0.0:8112`, or `interface`/`port` in `web.conf` |
| JSON API | `POST /json` on the web port |
| health URL | `GET /` → `200` once the web server is up |
| path prefix | `base` in `web.conf`, or the `X-Deluge-Base` header (below) |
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

### Under a path prefix

There are two switches and they answer two different proxies:

- `base` in `web.conf` (default `/`, `deluge/ui/web/server.py:54`) or
  `deluge-web --base /deluge` (`deluge/ui/web/web.py:52-57`, applied at
  `deluge/ui/web/server.py:723`). The web UI builds its links, its assets and
  its session cookie path under this base, and it also accepts requests that
  still carry the first path segment: `getChildWithDefault` treats the first
  request whose path equals `base.strip('/')` as the root
  (`deluge/ui/web/server.py:616-628`). This is the one that works behind a
  proxy that does **not** strip the prefix, such as the Gateway forwarding
  `/deluge/...` unchanged.
- `X-Deluge-Base: /deluge` on each request. It overrides only the base used to
  build links and the cookie path (`deluge/ui/web/server.py:618-621`,
  `deluge/ui/web/auth.py:103-109`); the application itself still expects the
  stripped path. A proxy that **strips** the prefix can keep `base: /` and send
  this header, or set `base: /deluge` and strip, which also works because the
  app sees `/` and serves the root.

Set one, not both: a header whose prefix disagrees with `base` builds links the
app does not serve.

### What is in the image

- Deluge 2.2.0, the daemon and the web UI.
- libtorrent 2.1.3 or 1.2.20 and Boost.Python 1.92.0 (1.86.0 with libtorrent 1.2), both linked statically into
  the one extension module.
- mimalloc 3.7.1, preloaded.
- `unrar` 7.23 (from `ghcr.io/linuxserver/unrar`, Alpine build).

Deluge's `Extractor` plugin finds its tools on `PATH`
(`deluge/plugins/Extractor/deluge_extractor/core.py:61`): `.rar` is
`unrar x -o+ -y` (`:70`). The plugin is off unless `enabled_plugins` names it;
unrar is present for when it is.

## Configuration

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
(`deluge/ui/web/auth.py:122-130`). The defaults in `web.conf`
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

### Web login off behind the box login

The image carries one patch to Deluge 2.2.0,
[`patches/web-auth-bypass.patch`](../patches/web-auth-bypass.patch). It adds a
`web.conf` key, `auth_bypass_subnets`, a list of CIDRs whose default `[]` is
exactly upstream behaviour. A request whose client address is in one of them is
treated as an admin session: the JSON handler's `Auth.check_request` gives it
`AUTH_LEVEL_ADMIN` (`deluge/ui/web/auth.py:150-209`), and `auth.check_session`
reports a valid session so the UI skips its login dialog
(`deluge/ui/web/auth.py:241-251`). `auth.login` still succeeds, so an Arrs-style
client that sends the password is unaffected. Set it to the pod or proxy
network that box's own login sits in front of:

```json
{"format": 1, "file": 2}
{"auth_bypass_subnets": ["10.42.0.0/16"]}
```

The web process reads `web.conf` at start, so the key arrives with a restart.
Malformed entries are logged and ignored.

### Session settings preset

Deluge has no file for libtorrent session settings, and its
`Core.apply_session_settings` is not exported to the web API
(`deluge/core/core.py:239`). The image therefore ships a small core plugin,
`SessionSettings` (built from `plugin/` at image build time, the form Deluge's
plugin manager scans for). With `enabled_plugins` naming it in `core.conf`, it
reads `/config/session-settings.json` when it is enabled at every daemon start
and applies each key through `apply_session_settings`; an unknown name is
logged and skipped, so one preset file can serve both libtorrent lines:

```json
{"send_buffer_watermark": 1048576, "alert_queue_size": 2000}
```

The chart writes the file from the box preset. `sessionsettings.reload`
re-reads it without a restart, and
`sessionsettings.get_session_settings(["<name>"])` reads applied values back.
ltconfig is deliberately not shipped: it has been unmaintained since 2021 and
does not run on Deluge 2.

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

### The desktop thin client

The daemon's RPC port, 58846, is the same TLS interface the GTK thin client
uses. It authenticates with the users in `/config/auth` (the `localclient`
line, plus any the chart writes), not with the web password. It binds to
localhost until `allow_remote: true` is set in `core.conf`
(`deluge/core/rpcserver.py:408-412`); the chart then exposes 58846 as an
optional second port for a desktop running the client. Nothing of the client
is in this image.

## Design notes

### Process model

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the chosen entry point is
started directly; there is no s6, no gosu and no shell entrypoint. The runtime
carries no pip, no wheel and no compiler: setuptools stays only because Deluge
imports `pkg_resources`, and Deluge's tests and GTK UI and Twisted's test
runner are removed.

### The libtorrent build

Both lines are compiled here rather than taken from a wheel because the wheels
are not the build this image wants: the qBittorrent image's default variant is
libtorrent 1.2.20, and 2.1 is what Deluge is tested against. The CMake build
compiles the C++ core statically into the Python extension module
(`-DBUILD_SHARED_LIBS=OFF`), Boost.Python is built as a static `-fPIC` library
and linked in, and the result is stripped. The runtime carries one
`libtorrent*.so`; its `DT_NEEDED` entries beyond the base image are libpython,
libssl, libcrypto, libstdc++ and musl. The build fails if `import libtorrent`
does not report the `LIBTORRENT_VERSION` it was given, or if the module still
names a Boost shared library, and `test.sh` reads the same version back from
the running daemon.

musl's loader resolves an extension's symbols at load time and does not fall
back to the executable the way glibc does, so libpython is linked last
(`CMAKE_CXX_STANDARD_LIBRARIES`) and becomes the module's `DT_NEEDED`. Alpine's
stock `python:3.12-alpine` does not carry `libstdc++`, so the runtime installs
it.

On the 2.1 line the build also asks CMake for ABI 1; [Pins to lift](building.md#pins-to-lift) says why.
The 1.2 line has no such switch.

A compiled-defaults patch would be applied here, in this image's builder, the
way `apps/qbittorrent/patches/libtorrent/1.2.20/` is applied to qBittorrent's
build. This image has no profile axis and applies none.

### Why mimalloc

Both entry points run their whole Python process on mimalloc 3.7.1
(`LD_PRELOAD=/usr/local/lib/libmimalloc.so`): Python's own objects and every
libtorrent worker thread allocate through it. On musl, glibc's malloc and
arenas are not the allocator libtorrent's threading was tuned against, and the
allocator is the one build axis qBittorrent's image already treats as part of
its profile. It is the same release qBittorrent's image pins, built with its
options: `MI_LIBC_MUSL=ON`, `MI_NO_OPT_ARCH=ON` (mimalloc's own
`-march=armv8.1-a` would fault on an ARMv8.0 core), and `MI_SECURE`,
`MI_DEBUG`, `MI_STATS` and `MI_PROFILE` off, because nothing reads the last
two and a Release build turns both on. There is no `MIMALLOC_*` environment
tuning. The smoke test proves it is live by starting `deluged` with
`MIMALLOC_VERBOSE=1` and reading `mimalloc: process init` from its first
output (`mimalloc/src/heap/process.c:760`). Renovate groups this pin with
qBittorrent's, so one version reaches both images.

### The web auth patch

[`patches/web-auth-bypass.patch`](../patches/web-auth-bypass.patch) is the one
patch to Deluge's own tree. It adds `auth_bypass_subnets`, default `[]`, and
leaves upstream behaviour untouched; Deluge has no upstream change for it and
carries it here. [`patches/README.md`](../patches/README.md) has the row.
