# Patches

Applied in the image build to pyrosimple 2.14.2 installed in
`/opt/pyrosimple/lib/python*/site-packages`.

| patch | what it does | why | upstream |
|---|---|---|---|
| `pyrosimple-default-directory.patch` | `rtcontrol`'s `--move-and-set`, `--copy-and-set`, `--symlink-and-set` and `--hardlink-and-set`, plus the `PathMover` job, refuse to move when the target resolves to the daemon's default directory or a parent, before stopping the torrent or touching files. | rTorrent 0.16.30 refuses `d.directory.set` on those protected paths, so the move would leave files at the target and the torrent pointing at the old directory. | PR candidate. |
