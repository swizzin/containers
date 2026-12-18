# Third-party and licences

## Third-party and licences

The exact pins are in the Dockerfile.

| component | source | licence |
|---|---|---|
| rTorrent | [rakshasa/rtorrent](https://github.com/rakshasa/rtorrent) | GPL-2.0-or-later |
| libtorrent | [rakshasa/rtorrent](https://github.com/rakshasa/rtorrent) | GPL-2.0-or-later |
| c-ares | [c-ares/c-ares](https://github.com/c-ares/c-ares) | MIT |
| curl | [curl.se](https://curl.se) | curl licence |
| mimalloc | [microsoft/mimalloc](https://github.com/microsoft/mimalloc) | MIT |
| PHP, tini, Alpine | Alpine packages | see each package |

The image is GPL-2.0-or-later
(`org.opencontainers.image.licenses=GPL-2.0-or-later`). Its corresponding source
is the rTorrent release pair named in the image's version label, plus the pins
in this directory's Dockerfile.
