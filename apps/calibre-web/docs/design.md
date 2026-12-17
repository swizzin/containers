# How the image works

The running details, configuration and design notes. The short version is in the [README](../README.md).

## Running it

```sh
docker run -d \
  --name calibre-web \
  --read-only --tmpfs /tmp \
  --user 65534:65534 \
  -v /srv/calibre-web:/config \
  -v /srv/calibre:/books:ro \
  -p 8083:8083 \
  ghcr.io/swizzin/calibre-web:0.6.27
```

| item | value |
|---|---|
| user | `65534:65534`; any uid:gid works |
| config | `/config` (`app.db`, `gdrive.db`, `calibre-web.log`, `cache/`) |
| `HOME`, `CALIBRE_DBPATH` | `/config` |
| cache | `/config/cache` (`CACHE_DIRECTORY`) |
| temp files | `/tmp` |
| port | `8083`, or `CALIBRE_PORT` |
| health URL | `GET /login` → `200` once the server is up |
| entrypoint | `/usr/bin/tini -- /usr/local/bin/cps` |

The app creates `app.db` and `gdrive.db` itself on first start, under
`CALIBRE_DBPATH` (`cps/constants.py`, `cps/config_sql.py`); it writes nothing
else outside `/config` and `/tmp`, so `--read-only` and any uid:gid work. The
port comes from `CALIBRE_PORT`, default 8083 (`cps/constants.py:141`).

`/login` is the page the `web.login` route serves (`cps/web.py:1381`), needs no
session and is what the smoke test polls; `/` answers `302` to
`/admin/dbconfig` on a fresh `/config`, because no library is configured yet.

### Under a path prefix

Calibre-Web understands the `X-Script-Name` header: the proxy strips its prefix
from the path and sends the prefix in the header, and the app redirects and
builds links under it (`cps/reverseproxy.py:85`, `cps/__init__.py` wraps the
WSGI app with `ReverseProxied`). For a mount at `/books`:

```
proxy_set_header X-Script-Name /books;
proxy_pass http://calibre-web:8083;
```

`SCRIPT_NAME` in the app's environment works too, for a server that cannot send
the header.

## Configuration

### The library

Calibre-Web needs a Calibre library, a directory with a `metadata.db` in it: it
reads that database rather than creating one, and refuses a path without one
(`cps/db.py` `check_valid_db`, `cps/admin.py` "DB Location is not Valid"). Point
it at the library in *Admin → Basic Configuration → Calibre Database
Directory*.

For a library that is new and empty, the image ships Calibre's own empty-library
schema at `/usr/share/calibre-web/empty-library/metadata.db`. It is generated at
build time from Calibre v9.20.0's `resources/metadata_sqlite.sql` (pinned by tag
and sha256 in the Dockerfile) with a generated library UUID; the script's own
pragmas set the schema version and application id. The image's smoke test
proves Calibre-Web accepts it. Copy it into the library directory once:

```sh
cp /usr/share/calibre-web/empty-library/metadata.db /srv/calibre/metadata.db
```

Adding books is Calibre's job (or Calibre-Web's upload, once it is configured
with write access to the library). The schema is Calibre's, so a library
created by Calibre and one seeded this way are the same shape.

### Environment

The app reads its paths from the environment the image sets (`HOME`,
`CALIBRE_DBPATH`, `CACHE_DIRECTORY`, `CALIBRE_PORT`); only `CALIBRE_PORT`
normally needs changing. Changing `CALIBRE_DBPATH` moves `app.db` and
`gdrive.db`; `CACHE_DIRECTORY` must stay writable with the root filesystem
read-only.

## Design notes

### Slim, and what a full image would take

The runtime carries Python and the two libraries the app binds through ctypes
(libmagic, ImageMagick), no build toolchain and no Calibre. Both libraries are
imported behind `try`/`except`, but conversion and file-type detection need them.
Calibre's `ebook-convert` is the only thing the slim image gives up; a `-full`
variant would add Calibre to the same runtime stage and change nothing else.

### Process model

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the app is started directly;
there is no s6, no gosu and no shell entrypoint. Nothing chowns at startup: the
app creates its state under `/config` as the uid it runs as.

### Base and dependencies

The Python base image and the Calibre-Web sdist are pinned by digest and by
version plus sha256. Everything installed on top of them comes from the base
image's Debian release branch or resolves from PyPI within the ranges the
release declares, so a build takes that branch's security fixes and the image's
digest records the exact set.
