# Tags in detail

How each tag moves, and the CPU each image needs. The short version is in the [README](../README.md#tags).

Pin by digest when the image itself has to stay the same:

```sh
docker pull ghcr.io/swizzin/qbittorrent@sha256:<digest>
```

A moving or rolling tag is re-pointed at every new build of its variant: a new
qBittorrent moves the rolling tag to a new `<qbt>-` tag, and a libtorrent patch
release, like an OpenSSL, Boost, Qt or Alpine bump, re-points both. The minor
tag is the one that is not pinned to a qBittorrent release: it re-points on
every build of its variant that carries a release of the same minor, so it
follows that minor's patch releases and every rebuild under them. It is for a
user whose trackers allow one qBittorrent minor and not the next; it is still a
moving tag, so pin its digest if the image itself has to stay put. This
repository builds one qBittorrent release at a time, so a minor's tag takes
rebuilds only while that minor is current: once the next minor ships, the old
minor's tag stays on its last build, as a versioned tag does once its release
is replaced. The exact versions an image was built from are in `/app/BUILD-INFO`
and its `org.opencontainers.image.description` label. `latest` changes
libtorrent line only with a new qBittorrent minor release, and only on purpose.
An immutable tag is never re-pushed: the jobs refuse to overwrite one, so
`sha-…` always means the same image. Each commit builds one release per line, so
the line is enough to keep every leg's immutable name distinct.

A tag whose last element is an architecture (`-amd64`, `-arm64`) is a single
image; a tag with no architecture is a multi-arch **manifest**. The per-arch
images a manifest is assembled from are pushed as `<qbt>-<variant>-amd64` and
`-arm64`: they are the manifest's inputs, re-pointed on every push, and not
intended for pinning. No per-arch image carries the minor name: it stands for
the manifest over both architectures, so the job that assembles a manifest is
the one that points it.

Tags from before this scheme (`5.3.0-lt1.2.20`, `5.3.0-lt2.1.2-10g`, ...) stay
where they are, but they are no longer pushed: they will not see another build.
The same goes for a tag from when the allocator was a separate axis (`-mimalloc`
in its name): the allocator is not in a tag, so the variant's own name is its
successor.


## CPU requirement

- `lt1.2` and `lt1.2-10g` (amd64), and `lt2.1` and `lt2.1-10g` (amd64), which
  includes `latest`: compiled with `-march=x86-64-v2` (SSE4.2, POPCNT, …), the
  baseline that runs on any x86-64 CPU from ~2009 on.
- The arm64 images of both lines: compiled for the `armv8-a` baseline (any
  64-bit ARM server).

`verify-binary.sh` asserts the exact architecture and `-march` of every build:
the ELF machine and the recorded `.GCC.command.line` flags (see
[Verification](verifying.md#verification)). An `x86-64-v2` build is checked by its flags:
every recorded `-march` is `x86-64` or `x86-64-v2` and no switch enables an
extension beyond it. Counting instructions cannot prove a baseline, because
OpenSSL's hand-written assembly carries BMI2 and AVX2 paths that it picks at run
time, only on a CPU that has them.
