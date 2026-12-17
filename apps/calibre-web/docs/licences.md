# Third-party and licences

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| Calibre-Web | GPL-3.0-or-later | the PyPI sdist |
| Calibre's `metadata_sqlite.sql` | GPL-3.0-or-later | the pinned Calibre tag |
| Python | PSF-2.0 | the base image |
| libmagic | BSD-2-Clause | the base image's Debian packages |
| ImageMagick | ImageMagick License | the base image's Debian packages |
| tini | MIT | the base image's Debian packages |

Calibre-Web is GPL-3.0-or-later, so this image is too
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). Its corresponding
source is the Calibre-Web release named in the image's version label, plus the
pins in this directory's Dockerfile (the Python base, Calibre's
`metadata_sqlite.sql`) recorded there by tag and digest.
