# Calibre-Web

Calibre-Web 0.6.27, the web interface for a [Calibre](https://calibre-ebook.com/)
library, from the upstream release on PyPI. Slim: the image does not carry
Calibre, so `ebook-convert` (format conversion) is not available. A `-full`
variant would add Calibre's binaries to the runtime stage and nothing else.

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is tini and the app is started directly;
there is no s6, no gosu and no shell entrypoint.

## Tags

| tag | what it is |
|---|---|
| `0.6.27` | moving: the latest build of this Calibre-Web release |
| `0.6` | moving: the latest build of this minor, patch releases included |
| `latest` | rolling: the latest build, any release |
| `sha-<12>` | immutable: this commit's build, a multi-arch manifest (amd64 + arm64) |

The per-arch images are `<version>-amd64` and `<version>-arm64`, the manifest's
inputs and not for pinning. Pull the app with
`docker pull ghcr.io/swizzin/calibre-web:0.6.27`.

## Runtime contract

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
| user | `65534:65534` |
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

### The library

Calibre-Web needs a Calibre library, a directory with a `metadata.db` in it: it
reads that database rather than creating one, and refuses a path without one
(`cps/db.py` `check_valid_db`, `cps/admin.py` "DB Location is not Valid"). Point
it at the library in *Admin → Basic Configuration → Calibre Database
Directory*.

For a library that is new and empty, the image ships Calibre's own empty-library
schema at `/usr/share/calibre-web/empty-library/metadata.db`. It is generated at
build time from Calibre v9.20.0's `resources/metadata_sqlite.sql` (pinned by tag
and sha256 in the Dockerfile) with a generated library UUID, and the image's
smoke test proves Calibre-Web accepts it. Copy it into the library directory
once:

```sh
cp /usr/share/calibre-web/empty-library/metadata.db /srv/calibre/metadata.db
```

Adding books is Calibre's job (or Calibre-Web's upload, once it is configured
with write access to the library). The schema is Calibre's, so a library
created by Calibre and one seeded this way are the same shape.

### Behind a reverse proxy under a path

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

## Building and testing

The version lives in `metadata.yaml`; the image has no default, so a hand build
passes it:

```sh
docker build --build-arg APP_VERSION=0.6.27 -t calibre-web:0.6.27 apps/calibre-web
apps/calibre-web/test.sh calibre-web:0.6.27
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp` and
an empty `/config`, then checks the login page, the first-run redirect, the
shipped library, PID 1, the uid and that `/config` got only the app's own files.

The build pins the PyPI release by sha256 (`CALIBREWEB_SHA256`) and the Python
base image by digest. Its Python dependencies resolve from PyPI within the
ranges the release declares; the image's digest records the set a build got.

## Licence

Calibre-Web is GPL-3.0-or-later, so this image is too
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). Its corresponding
source is the Calibre-Web release named in the image's version label, plus the
pins in this directory's Dockerfile (the Python base, Calibre's
`metadata_sqlite.sql`) recorded there by tag and digest.
