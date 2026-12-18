# How this repository works

The layout, the workflows, and how a pin moves. For using the images, see the [README](../README.md).

## Layout

One directory per image, `apps/<name>/`, holding its Dockerfile, its `conf/`
(configuration and helper scripts copied into the image), its `patches/` (build
patches, one README row each), its `metadata.yaml` (the upstream version
Renovate bumps and the package description), its `test.sh` (the smoke test the
generic workflows run), its `testdata/` if the test has fixtures, and its
README. qBittorrent predates the layout and keeps its own build: its Dockerfile,
`conf/`, `patches/`, `hack/` and workflows
(`.github/workflows/qbittorrent-*.yml`) are unchanged in substance, because its
build is a compile matrix rather than a single base image.

`.github/workflows/apps.yml` builds the simple apps on a push to main: each
changed app for amd64 and arm64 on native runners, its `test.sh` on each,
then the multi-arch manifests, pushed and signed. `apps-pull-request.yml` does
the build and the test for a pull request and pushes nothing. qBittorrent has
its own set: `qbittorrent-build.yml` (the compile matrix), `qbittorrent-image.yml`
(one leg) and `qbittorrent-pull-request.yml` (the two baseline legs, for a pull
request). A pull request runs `.github/workflows/pull-request.yml` (actionlint,
shellcheck, hadolint, the tag scheme, the unrar gate) and
`.github/workflows/renovate-pins.yml` (the sha256s a Renovate bump leaves
stale), all of it on GitHub-hosted runners. `ci-failing.yml` turns a red run of
those build workflows into an issue.

## How a pin moves

A version here is an `ARG` in a Dockerfile, a `version:` or a variant's
`build_args` in an app's `metadata.yaml`, an image digest, or qBittorrent's
libtorrent patch pair. [Renovate](https://github.com/renovatebot/renovate) opens the pull request
for the version half; `.github/workflows/renovate-pins.yml` writes the rest on
that branch. `hack/pins.sh --write` fetches every `ADD --checksum` URL a
Dockerfile names and replaces the sha256 beside it with the file's own —
checking each variant again with its `build_args` overlaid on the Dockerfile,
and writing a variant's pair back into `metadata.yaml` where it lives.
`apps/qbittorrent/hack/lt-patches.sh` regenerates the patch pair when a
libtorrent bump moves to a release that has none. The push carries the Renovate
Pins App's token, so the build that proves the pin runs on the branch rather
than after a merge. A bump that lt-patches.sh stops on — an upstream line the
patch no longer matches — waits for a person, which is the point of the stop.

This is a rolling repository: a bump merges itself once its checks are green,
majors included, and a bump whose build fails stays red and open, which is the
whole gate. The checks are qBittorrent's baseline amd64 leg per libtorrent line,
a simple app's two architectures and `test.sh`, and the linters on every pull
request. Three `allowedVersions` rules stay. Two mark an image's identity
rather than hold a version back: each libtorrent line inside its own
major.minor (qBittorrent and Deluge build against both lines), and OpenSSL on
3.5, the LTS line the torrent clients are built against. The third keeps
Python, the base of the Deluge and Calibre-Web images, on 3.12. A new Python
minor is a new ABI for every compiled wheel, so it moves by hand.
`unrar` is the one pin whose own tag says nothing about its contents —
linuxserver builds whatever RARLAB last published, betas included — so
`pull-request.yml`'s "unrar is a RARLAB release" job reads RARLAB's release list
and fails while that minor is a beta; the stable release's next `-ls` bump
re-runs it and passes.

Nobody watches the runs, so `.github/workflows/ci-failing.yml` reports a failure
on main or on a `renovate/` branch as one "CI failing" issue, comments on it
while it stays red, and says when main is green again. The same pin check by
hand is `hack/pins.sh --check apps/*/Dockerfile`, which exits 1 on a mismatch.
One value stays a person's: a Boost move to another minor, whose tarball name is
an `ARG` that neither Renovate nor pins.sh writes.
