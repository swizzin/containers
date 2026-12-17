# Third-party and licences

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| mkbrr | GPL-2.0 | the release's static binary |
| par2cmdline-turbo | GPL-2.0 | built from its release source |
| pyrosimple | GPL-3.0-or-later | PyPI |
| bash, sox, git and the rest | each Alpine package's own | the pinned Alpine branch |
| Python | PSF-2.0 | Alpine |
| unrar | RARLAB freeware (`LicenseRef-UnRAR`) | `ghcr.io/linuxserver/unrar` |

The Dockerfile, the wrappers and the help text in this directory are
Apache-2.0 (`LICENSE`). The image is not: it redistributes Alpine packages and
four tools of their own, each under its own licence. The Dockerfile pins every
version and source archive, so the image can be rebuilt from them.

**unrar** is RARLAB's freeware utility, whose licence permits exactly this:

> 3. The UnRAR utility may be freely distributed. It is allowed to distribute
> UnRAR inside of other software packages.

It is taken from `ghcr.io/linuxserver/unrar`, which builds it from RARLAB's
source, and the complete licence text is RARLAB's `license.txt` in that source.
