# Pins, building and testing

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| the image's version | `metadata.yaml` | by hand, when the tool set changes |
| Alpine base | `ALPINE_IMAGE` by digest | Renovate |
| `unrar` | `UNRAR_IMAGE` by tag and digest | Renovate, grouped with every other image's |
| mkbrr | version and two per-arch sha256 values | Renovate moves the version; the checksums are replaced by hand |
| par2cmdline-turbo | version and sha256 | Renovate moves the version; the checksum is replaced by hand |
| pyrosimple | `PYROSIMPLE_VERSION` | Renovate |
| pyrosimple patches | `apps/toolbox/patches/` | by hand when pyrosimple bumps |
| Alpine packages | resolved at build time | nobody: the image digest records the set |

The version lives in `metadata.yaml`; the generic workflows read it there and
pass it as `APP_VERSION`. The Dockerfile does not default it, so a hand build
passes it too:

```sh
docker build --build-arg APP_VERSION=<version> -t toolbox:<version> apps/toolbox
apps/toolbox/test.sh toolbox:<version>
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp`, an
empty `$HOME` and the two fixture archives under `testdata/` bind-mounted, then
checks that each tool answers its version (the whole `toolbox-help` list, with
`ssh -V` and par2's own banner standing in where a tool has no `--version`),
that mkbrr creates a torrent and inspects it, that 7z, unzip and unrar list a
fixture, that par2 builds and verifies a recovery set, that `ssh-keygen` works
as the arbitrary uid, that `rtcontrol` takes its URL from `RTORRENT_RPC_URL`,
that `rtcontrol` and `PathMover` refuse moves to the default directory and its
parents, that a login shell shows the tool list while a command run through one
does not, and that nothing outside `/data`, `$HOME` and `/tmp` can be written.

The two fixtures are this repository's own: `fixture.zip` and `fixture.rar` each
hold one file with one line of text, so testing the archive tools redistributes
nothing third-party.
