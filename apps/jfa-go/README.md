# jfa-go

jfa-go 0.6.0, the page that invites people onto a
[Jellyfin](https://jellyfin.org/) server: it hands out invite links, creates the
accounts they name, and can notify the person by email, Telegram, Discord or
Matrix. Built from the upstream release tarball with upstream's own Makefile:
the Go binary plus the TypeScript/esbuild and Tailwind frontend and the language
files are embedded in the binary.

## Tags

| tag pattern | example | moves? | what it is |
|---|---|---|---|
| `<version>` | `0.6.0` | yes, every build of this release | the versioned tag |
| `<minor>` | `0.6` | yes, every build of this minor | patch releases and rebuilds included |
| `latest` | `latest` | yes, every build | the latest release |
| `sha-<12>` | `sha-0123456789ab` | no, immutable | this commit's multi-arch manifest |
| `<version>-<arch>` | `0.6.0-amd64` | yes | a manifest input, not for pinning |

### Variants

| variant | suffix | what differs | when to pick it |
|---|---|---|---|
| none | — | one image carries every tag | the only choice |

Pin by digest (`@sha256:…`) when the image itself has to stay put; a moving tag
is re-pointed by the next build. To ride patch releases, follow `<minor>`.

Pull the app with `docker pull ghcr.io/swizzin/jfa-go:0.6.0`.

## Running it

```sh
docker run -d \
  --name jfa-go \
  --read-only --tmpfs /tmp \
  --user 65534:65534 \
  -v /srv/jfa-go:/config \
  -p 8056:8056 \
  ghcr.io/swizzin/jfa-go:0.6.0
```

| item | value |
|---|---|
| user | `65534:65534`; any uid:gid works |
| config | `/config` (`config.ini`, `db/`, `backups/`, the stores named in `[files]`) |
| `HOME`, `XDG_CONFIG_HOME` | `/config` |
| temp files and cache | `/tmp` (`XDG_CACHE_HOME`, `TMPDIR`) |
| port | `8056`, or `[ui] port`, `-port`, `JFA_PORT` |
| health URL | `GET /` → `200` |
| entrypoint | `/opt/jfa-go/jfa-go`, default args `-data /config` |

`-data` is the one directory the app writes (`args.go:21-27` at v0.6.0); with
`-config` unset, `config.ini` is the one file in it, and every other store the
`[files]` section names is given a path under it (`config.go:174-181`). The
badger database is `<data>/db` (`main.go:316-318`) and backups go to
`<data>/backups` (`config.go:283`). `/tmp` holds the daemon socket, a crash
report if one is written (`log.go:14`, `exit.go:83`), and the empty
`/tmp/goimports` directory that a linked package creates at startup. Nothing
else is written, which is why `--read-only` and any uid:gid work.

The image's `/config` is owned by `65534:65534`, so a fresh volume mounted
there takes that owner; the app creates its own files.

### Under a path prefix

Two settings in `config.ini` place the app under a prefix, both read at startup:

```ini
[ui]
url_base = /jfa-go
jfa_url = https://box.example.com/jfa-go
```

`url_base` is the prefix the proxy forwards unchanged; the app builds its links
with it (`config.go:156`), serves the admin page at the prefix without a
trailing slash, and answers `/jfa-go/` with a 301 back to `/jfa-go` (gin's
trailing-slash redirect, `gin.go:202`). `jfa_url` is the full public URL, and
it is what invite links are built from. The proxy sends `Host` and
`X-Forwarded-Proto`; `ui.use_proxy_host = true` makes the app prefer them
(`config/config-base.yaml:272-290`). No path is stripped.

## Configuration

The Jellyfin account and every other setting come from `config.ini`
(`[jellyfin] server`, `username`, `password`); the app signs in at startup and
exits when that is refused (`main.go:454-456`), so the file has to be there
before the process. A deployment writes it before it starts the app; the
[s5n](https://github.com/swizzin/s5n) chart does so from an init container,
with the Jellyfin administrator the app signs in as.

### First start

A fresh `/config` is the setup wizard. The app writes the default
`config.ini` with `first_run = true` (`main.go:224-244`), binds `0.0.0.0:8056`
(`main.go:596-611`), and registers only the setup routes
(`main.go:624-627`, `router.go:312-318`), so `GET /` is the setup page
(`setup.go:15`). Saving the wizard writes the real settings and serves the admin
page from then on. The image's smoke test starts it exactly this way.

### Updating

The binary is built with `UPDATER=docker`, so jfa-go's own update check reports
a new image rather than replacing itself in place. Update by pulling a newer
image; nothing under `/config` is rewritten by the check.

## Design notes

### Embedded frontend

The Makefile's default `internal` asset build compiles the TypeScript/esbuild
and Tailwind frontend into the binary, so the runtime holds one file and no data
directory. The `external` asset build exists for upstream's own container patch
to `setup.html`; this image does not use it.

### No Matrix E2EE, no cgo

The `e2ee` build tag needs libolm and cgo, and this deployment talks to Jellyfin
only, so it is off and the binary is pure Go (`CGO_ENABLED=0`). Everything else
in the release is compiled in.

### Process model

The image runs unprivileged with a read-only root filesystem, as any uid:gid,
under Pod Security `restricted`. PID 1 is the app itself and there is no shell,
no s6, no gosu and no entrypoint script; the distroless base has no shell at
all, which is why `test.sh` observes it from outside. The working directory is
the data path because `loadHTML` reads a permission error in the working
directory as "a custom template", and the distroless `/home/nonroot` gives that
to any other uid.

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| jfa-go 0.6.0 | the tarball URL and `JFA_SHA256` | Renovate moves `metadata.yaml`; the checksum is replaced by hand |
| Go base | `GO_IMAGE` by digest | Renovate |
| distroless runtime | `RUNTIME_IMAGE` by digest | Renovate |
| npm packages | `package-lock.json` in the release | the release itself; resolved at build time |

The version the generic workflows build is `metadata.yaml`'s; the image has no
default, so a hand build passes it:

```sh
docker build --build-arg APP_VERSION=0.6.0 -t jfa-go:0.6.0 apps/jfa-go
apps/jfa-go/test.sh jfa-go:0.6.0
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp` and
an empty `/config`, then checks the first-run setup page, the embedded
stylesheet, the version in the log, PID 1, the uid and that `/config` got only
`config.ini`.

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| jfa-go | MIT | the upstream release tarball |
| Go standard library | BSD-3-Clause | the Go base image |
| esbuild, Tailwind and the other frontend packages | MIT (each package's own) | `package-lock.json`, build time only |
| distroless static base | Apache-2.0 plus Debian package licences | `gcr.io/distroless/static-debian12` |

jfa-go is MIT, so this image is too
(`org.opencontainers.image.licenses=MIT`). Its corresponding source is the
jfa-go release named in the image's version label, plus the pins in this
directory's Dockerfile (the Go base, the distroless runtime, the tarball's
sha256) recorded there by tag and digest.
