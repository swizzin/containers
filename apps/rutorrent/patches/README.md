# Patches

Applied in the image build (`Dockerfile`, the `rutorrent` stage) to ruTorrent
5.3.29. They are patches, not a patched copy of the tree, so a ruTorrent bump
shows what may need re-reading.

| patch | what it does | why | upstream |
|---|---|---|---|
| `rutorrent-geoip-country.patch` | `plugins/geoip/lookup.php` falls back from `->city()` to `->country()` and takes a city name only when the record has one. | The image ships DB-IP Lite **Country** (8 MB against City's 122 MB); the bundled reader refuses `city()` on a Country database. | Deployment-specific. A database-type setting would be the upstreamable form. |
| `rutorrent-create-mkbrr.patch` | Adds `plugins/create/mkbrr.sh` with mktorrent's argument contract, the piece-size-exponent line in `action.php`, the `plugin.info` entry and the `conf.php` comment. | mkbrr is the image's default torrent builder; ruTorrent has no mkbrr backend. | PR candidate, see below. |
| `rutorrent-task-run-as-web.patch` | `rTask::start()` always sets `FLG_RUN_AS_WEB`; the task's command then runs in the php-fpm container instead of through rTorrent's `execute`. | The task tools (mkbrr, mediainfo, ffmpeg, sox, unrar) are in the web image, not the rtorrent image. `kill()` and `check()` already take the flag from the task directory, so both work for a web task. | PR candidate as an option (for example `$runTasksAsWeb`), not as a hard change. |
| `rutorrent-default-directory.patch` | `php/rtorrent.php` drops `d.set_directory` for an add or magnet aimed at the daemon's default directory (normalised), and `plugins/datadir/` refuses an add-path move whose destination is that directory or a parent before moving or removing anything (`d.directory_base.set` moves still work). | rTorrent 0.16.30 refuses `d.directory.set` on `directory.default` and its parents as protected paths. An add still reports success while the torrent stays inactive, and a datadir move leaves the files moved while rTorrent keeps the old path. | PR candidate. |

## mkbrr PR candidate

mkbrr v1.30.0 creates v1 torrents only; the plugin's internal hybrid writer
still handles a ticked hybrid box (`$useInternalHybrid` remains true).
`--private=false` mirrors `mktorrent.sh`: the plugin sets the private flag from
the request afterwards in `correct.php`.

> **create: add mkbrr as a torrent creator**
>
> mkbrr (https://github.com/autobrr/mkbrr) is a maintained Go torrent creator
> that is fast on large trees and enforces common private-tracker piece-size
> rules. It takes the piece-size exponent like mktorrent, so the action needs
> the same `log($piece_size, 2)` conversion.
>
> - `plugins/create/mkbrr.sh`: a wrapper with mktorrent.sh's argument
>   contract. It creates a public v1 torrent in the task directory with
>   `-t dummy -l <exponent> --private=false -q`, then runs `correct.php` as
>   the other wrappers do.
> - `plugins/create/action.php`: treat `mkbrr` like `mktorrent` for the
>   piece-size exponent.
> - `plugins/create/plugin.info`: add `mkbrr.sh` to `rtorrent.script.error`.
> - `plugins/create/conf.php`: list `mkbrr` among the valid choices.
>
> mkbrr has no hybrid output at 1.30.0, and the action already falls back to
> the internal writer when the hybrid box is ticked.
>
> Tested on ruTorrent 5.3.28 against rTorrent 0.16.29: a 64 KiB file with a
> 32 KiB piece size yields a torrent that ruTorrent's own `Torrent` reader
> parses with `piece_length() == 32768`.
