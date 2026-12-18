# Pins, building and testing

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


## Building and testing

```sh
docker build --build-arg APP_VERSION=<version> -t rutorrent:slim apps/rutorrent
apps/rutorrent/test.sh rutorrent:slim

docker build --build-arg APP_VERSION=<version> --build-arg IMAGE_VARIANT=full \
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
