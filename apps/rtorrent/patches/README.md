# Patches

Two patches against ruTorrent 5.3.28, applied in the image build
(`Dockerfile`, the `rutorrent` stage). Both are kept as patches rather than a
patched copy of the tree so a ruTorrent bump shows what may need re-reading.

## `rutorrent-geoip-country.patch`

The image ships DB-IP Lite **Country** rather than City (8 MB against 122 MB).
The core `geoip` plugin reads its database with `->city()` unconditionally, and
the bundled GeoIP2 reader refuses that call on a Country database (it throws
`BadMethodCallException`), so every peer would show as unknown. The patch
catches that refusal, asks `->country()` instead, and takes a city name only
when the record has one. This one is deployment-specific and is not meant for
upstream as it stands; a configuration key for the database type would be the
upstreamable form.

## `rutorrent-create-mkbrr.patch`

Adds [mkbrr](https://github.com/autobrr/mkbrr) as a torrent creator for the
`create` plugin:

- `plugins/create/mkbrr.sh`, a wrapper with the same argument contract as
  `mktorrent.sh` (task number, php, tool, path, piece-size exponent, user, task
  dir, hybrid flag);
- the piece-size line in `plugins/create/action.php` (mkbrr, like mktorrent,
  takes the exponent of 2, not bytes);
- the `mkbrr.sh` entry in `plugin.info`'s `rtorrent.script.error` list, the
  list of wrapper scripts the plugin will load;
- the valid choice in `plugins/create/conf.php`'s comment.

mkbrr v1.30.0 creates v1 torrents only; the plugin's internal hybrid writer
still handles a ticked hybrid box (`$useInternalHybrid` remains true).
`--private=false` mirrors `mktorrent.sh`: the plugin sets the private flag from
the request afterwards in `correct.php`.

### Would-be pull request to Novik/ruTorrent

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
>   the other wrappers do. Hybrid torrents are left to the internal writer:
>   mkbrr has no hybrid output at 1.30.0, and the action already falls back to
>   `inner` when the hybrid box is ticked.
> - `plugins/create/action.php`: treat `mkbrr` like `mktorrent` for the
>   piece-size exponent.
> - `plugins/create/plugin.info`: add `mkbrr.sh` to `rtorrent.script.error`.
> - `plugins/create/conf.php`: list `mkbrr` among the valid choices.
>
> Tested on ruTorrent 5.3.28 against rTorrent 0.16.29: creating a 64 KiB file
> with a 16 KiB piece size yields a torrent that ruTorrent's own `Torrent`
> reader parses with `piece_length() == 16384`.
