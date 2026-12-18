# Third-party and licences

The exact pins are in the Dockerfile.

| component | source | licence |
|---|---|---|
| ruTorrent | [Novik/ruTorrent](https://github.com/Novik/ruTorrent) | GPL-3.0-or-later |
| `Dracula` theme | [dracula/rutorrent](https://github.com/dracula/rutorrent) | MIT |
| `ModernUI`, `ModernUI-Light` | [blu3bird23/ruTorrent-ModernUI](https://github.com/blu3bird23/ruTorrent-ModernUI) | GPL-3.0 |
| `Material3` | [sheriffmarley/ruTorrent-Material3](https://github.com/sheriffmarley/ruTorrent-Material3) | GPL-3.0 |
| `club-QuickBox` | [QuickBox/club-QuickBox](https://github.com/QuickBox/club-QuickBox) | Unlicense (public domain) |
| `fixdate` plugin | [noctuum/rutorrent-plugin-fixdate](https://github.com/noctuum/rutorrent-plugin-fixdate) | MIT |
| `mkbrr` | [autobrr/mkbrr](https://github.com/autobrr/mkbrr) | GPL-2.0-or-later |
| `mktorrent` | [pobrn/mktorrent](https://github.com/pobrn/mktorrent) | GPL-2.0-or-later |
| `unrar` | `ghcr.io/linuxserver/unrar` | freeware |
| DB-IP Lite Country | [DB-IP](https://db-ip.com) | CC BY 4.0 |
| PHP, nginx fixture, Alpine | Alpine packages | see each package |

RARLAB's UnRAR is freeware: it may be used to handle RAR archives without
charge, but not to develop a RAR-compatible archiver or re-create the RAR
compression algorithm. This image only extracts RAR archives.

ruTorrent is GPL-3.0-or-later, so this image is
(`org.opencontainers.image.licenses=GPL-3.0-or-later`). Its corresponding source
is the release named in the image's version label, plus the pins in this
directory's Dockerfile.
