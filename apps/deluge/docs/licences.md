# Third-party and licences

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| Deluge | GPL-3.0-or-later | the PyPI sdist, plus `patches/` |
| libtorrent | BSD-3-Clause | the pinned tarball |
| Boost.Python | BSL-1.0 | the pinned tarball |
| mimalloc | MIT | the pinned tarball |
| unrar | RARLAB freeware (`LicenseRef-UnRAR`) | `ghcr.io/linuxserver/unrar` |
| Python, Alpine packages | each package's own | the base image |

Deluge is GPL-3.0-or-later, so this image is too
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). It also redistributes
libtorrent (BSD-3-Clause), Boost.Python (BSL-1.0), mimalloc (MIT) and UnRAR
(RARLAB's freeware, from the pinned `ghcr.io/linuxserver/unrar` image), each
built from or taken at the pin named in this directory's Dockerfile. The corresponding
source is the Deluge release in the image's version label and the patch in
`patches/`, plus the libtorrent, Boost and mimalloc tarballs pinned by version
and sha256 in the Dockerfile, and the build steps there.
