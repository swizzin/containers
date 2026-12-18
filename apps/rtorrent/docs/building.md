# Pins, building and testing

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

## Building and testing

```sh
docker build --build-arg APP_VERSION=<version> -t rtorrent apps/rtorrent
apps/rtorrent/test.sh rtorrent
```

`test.sh` runs the image as an arbitrary non-root uid with a read-only root
filesystem, an empty `/config` and an empty socket directory, then asks
`system.client_version` over the SCGI socket and checks the allocator, PHP and
the filesystem rules. The image is about 45 MB on amd64.
