# Pins, building and testing

## Pins and updating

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
root, tmpfs `/tmp` and one `/config` (a fresh one, with the `core.conf` and
preset the chart writes) shared through
`--network container:<daemon>`, then checks the web page, that an empty
`auth_bypass_subnets` still needs a login, the default password over `/json`,
`web.connect` to the local daemon, that the daemon reports the libtorrent the
image imports, that `SessionSettings` applied a preset value, that an added
magnet appears and the alert thread survives it with no traceback, that a
listed subnet gets an admin session without a cookie, that mimalloc is live
under `MIMALLOC_VERBOSE=1`, that `unrar` runs, the uid, PID 1, and that
`/config` and `/tmp` are the only trees either process wrote. It runs against both variants.

| pin | where | who bumps it |
|---|---|---|
| Deluge 2.2.0 | `metadata.yaml`, the PyPI URL and `DELUGE_SHA256` | Renovate moves `metadata.yaml`; the checksum is replaced by hand |
| libtorrent 2.1.3 / 1.2.20 | `LIBTORRENT_VERSION` + `LIBTORRENT_SHA256`, per variant in `metadata.yaml` | Renovate moves versions; the checksums are replaced by hand |
| Boost 1.92.0 (1.86.0 for lt1.2) | `BOOST_VERSION`, `BOOST_SHA256`; the lt1.2.20 variant's in `metadata.yaml` | Renovate moves the version; the rest by hand |
| mimalloc v3.7.1 | `MIMALLOC_TAG` + `MIMALLOC_SHA256` | Renovate moves the tag; the checksum is replaced by hand |
| Python base, unrar | `PYTHON_IMAGE`, `UNRAR_IMAGE` by digest | Renovate |
| Alpine packages, PyPI dependencies | resolved at build time | nobody: the image digest records the set |

The build pins the PyPI sdist, the libtorrent tarball, the Boost tarball, the
mimalloc tarball and the Python base image by version and sha256/digest.
Deluge's Python dependencies resolve at build time within their declared
ranges, except for two bounds the pinned release needs; "Pins to lift" says why
each exists and when it can go. The image's digest records the set a build got.

### Pins to lift

These are workarounds for Deluge 2.2.0, not properties of this image. Each
names the change in Deluge's own tree that makes it removable.

- **`setuptools<82`.** `deluge/pluginmanagerbase.py:16` imports
  `pkg_resources` at startup, and setuptools 82.0.0 removed that module. Deluge
  develop replaced the plugin finder without it in
  [`8fb098d`](https://github.com/deluge-torrent/deluge/commit/8fb098dca839)
  ("pluginmanager: new plugin finder using stdlib without pkg_resources",
  2026-03-06). Lift the cap when a Deluge release contains that commit.
- **`pyopenssl<26.3`.** `deluge/crypto_utils.py:112` builds the daemon's RPC
  TLS certificate request with `OpenSSL.crypto.X509Req`, which pyOpenSSL
  26.3.0 removed with the rest of its deprecated CSR support. Deluge develop
  moved certificate generation to `cryptography` in
  [`c31314d`](https://github.com/deluge-torrent/deluge/commit/c31314dded6a)
  (PR #514, "replace deprecated calls in certificate generation",
  2026-11-22). Lift the cap when a Deluge release contains that commit.
- **The libtorrent ABI-1 CMake edit.** libtorrent 2.1's CMake maps
  `deprecated-functions=ON` to `TORRENT_ABI_VERSION=2` while its b2 build and
  its published Python wheels map the same option to ABI 1
  (`CMakeLists.txt:745`, `Jamfile:703`); Deluge 2.2.0 sets the deprecated
  `ignore_resume_timestamps` (`deluge/core/core.py:120`) and exits under ABI 2.
  The build `sed`s the CMake line to ABI 1. It can go when libtorrent's CMake
  writes ABI 1 for that option (or when Deluge stops setting deprecated-only
  settings on the 2.1 line). The 1.2 line needs no edit.
