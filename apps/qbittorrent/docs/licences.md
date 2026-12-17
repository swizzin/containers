# Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| qBittorrent | GPL-3.0-or-later as a binary (GPL-2.0-or-later source) | the `release-5.3.1` tag |
| libtorrent | BSD-3-Clause | the `v1.2.20` or `v2.1.3` tag |
| OpenSSL | Apache-2.0 | `openssl-3.5.9` |
| Boost | BSL-1.0 | the pinned Boost tags |
| Qt | LGPL-3.0 / GPL | the pinned build script |
| mimalloc | MIT | `v3.7.1` |
| unrar | RARLAB freeware (`LicenseRef-UnRAR`) | `ghcr.io/linuxserver/unrar` |
| Alpine packages | each package's own | the pinned Alpine branch |

**This repository** — the Dockerfile, the CI, the scripts and the libtorrent
patches — is Apache-2.0 (see `LICENSE`). That choice is deliberate: a patch or a
script under a permissive licence can be offered upstream to libtorrent or
qBittorrent, which a copyleft one could not.

**The image is not Apache-2.0**, and its OCI label says so:

```
org.opencontainers.image.licenses="Apache-2.0 AND GPL-3.0-or-later"
```

qBittorrent's `COPYING`, at the `release-5.3.1` tag this image is built from,
is explicit about the difference:

> The qBittorrent source code is licensed under the GNU General Public License,
> version 2 or (at your option) any later version (GPLv2+). However, the binary
> distribution is licensed under GNU General Public License, version 3 or (at
> your option) any later version (GPLv3+), because it contains GPLv3+ assets
> (eg images).

This image is a binary distribution, so GPL-3.0-or-later is what applies to it;
GPLv2+ describes the source you can rebuild. qBittorrent's COPYING also carries
an OpenSSL linking exception, which is what makes linking a statically built
OpenSSL possible at all. libtorrent is BSD-3-Clause, and Qt, OpenSSL, Boost and
zlib are under their own licences.

**Corresponding source**: the upstream release tags — qBittorrent
`release-5.3.1`, libtorrent `v1.2.20` or `v2.1.3` (the line the image was
built on), OpenSSL `openssl-3.5.9` (`OPENSSL_TAG`) and the versions of the rest
that the pinned build script selects — plus that line's directory under
`apps/qbittorrent/patches/libtorrent/` from this repository. Every pin, and the sha256 of the
build script and of the patch the image was built with, is recorded in
`/app/BUILD-INFO` inside the image, so the source can be rebuilt exactly rather
than approximately.

Redistributing the image is redistributing qBittorrent's binary: keep the
notice, and be able to point at that source.

The build itself is [userdocs/qbittorrent-nox-static](https://github.com/userdocs/qbittorrent-nox-static),
which does the heavy lifting: musl toolchain, static Qt, Boost, OpenSSL and
libtorrent. This repository only pins it, adds the libtorrent defaults patches
and packages the result.
