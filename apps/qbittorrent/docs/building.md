# How the image is built

The build matrix, the patches, the allocator, the pins, and building it yourself.

## The build matrix

| libtorrent | profile | CPU | arch | variant |
|---|---|---|---|---|
| 1.2.20 | base | baseline | amd64 | `lt1.2` |
| 1.2.20 | base | baseline | arm64 | `lt1.2` |
| 1.2.20 | 10g | baseline | amd64 | `lt1.2-10g` |
| 1.2.20 | 10g | baseline | arm64 | `lt1.2-10g` |
| 2.1.3 | base | baseline | amd64 | `lt2.1` |
| 2.1.3 | base | baseline | arm64 | `lt2.1` |
| 2.1.3 | 10g | baseline | amd64 | `lt2.1-10g` |
| 2.1.3 | 10g | baseline | arm64 | `lt2.1-10g` |

Every one of the eight legs links mimalloc; the profile changes two libtorrent
defaults, never the allocator.

The default and `10g` profiles differ only in two compile-only libtorrent
defaults (`send_not_sent_low_watermark` and `max_peer_recv_buffer_size`); four
other tunings are shared. The two libtorrent lines share that intent but each
has its own patch pair, generated from its own tag. The runtime profiles
(`light`/`1g`/`10g+`) are `qBittorrent.conf` presets, not image axes — they are
not built as tags. See [patches/libtorrent/README.md](../patches/libtorrent/README.md).

## Native builds

Every build compiles natively for its target: the build stage runs on the target
platform, so an amd64 image is compiled by an amd64 toolchain and an arm64 image
by an arm64 one. Building arm64 on an amd64 host works only with qemu binfmt
registered, and then the whole compile runs emulated (hours). CI builds every
leg on a runner of the leg's architecture.

The defaults are the safe build on purpose: `base` and `x86-64-v2`, so a bare
`docker build apps/qbittorrent` is an image that runs on any x86-64 CPU from
~2009 on, on the default libtorrent line. The `10g` profile is an opt-in,
because it is wrong for a box that did not ask for it.

## Patches

Each libtorrent line has its own compiled-defaults patch pair, generated from
that line's tag:

- `patches/libtorrent/1.2.20/patch` — the `10g` profile: six compiled-in
  libtorrent defaults.
- `patches/libtorrent/1.2.20/base.patch` — the `base` profile: the same six,
  except `send_not_sent_low_watermark` and `max_peer_recv_buffer_size` stay at
  the stock/baseline values.
- `patches/libtorrent/2.1.3/patch` and `patches/libtorrent/2.1.3/base.patch` —
  the same split for libtorrent 2.1.3, re-derived against that tag.

The `LT_VERSION` build arg selects the line, and its value is the directory
name the build script reads (`-lt v<LT_VERSION>`). See
[patches/libtorrent/README.md](../patches/libtorrent/README.md) for what each patch
does and why, the two values that differ between the profiles, and — for 2.1.3
— why the 2.x disk settings are not in it.

qBittorrent itself is built from the `release-5.3.1` tag **unpatched**. The
build script would otherwise fetch patches for the tag from
userdocs/qbittorrent-nox-static at build time; the Dockerfile puts a
comment-only file in that module's patch directory, which makes the script take
its local (empty) patch path instead. The build asserts that exactly one patch
was applied and that the qBittorrent tree is still the pristine tag.

## Allocator

Every image links [mimalloc](https://github.com/microsoft/mimalloc) **v3.7.1**,
on both libtorrent lines, both profiles and both targets. It is not a build arg
and no tag names it, so a build cannot leave it out: the object is compiled and
added to the link line unconditionally.

mimalloc is compiled to a single object file (`MI_BUILD_OBJECT`) with
`MI_OVERRIDE=ON` and `MI_LIBC_MUSL=ON`, and linked on the final link line through
`LDFLAGS`. Because the linker only pulls musl's `malloc.o`/`free.o`/… out of
`libc.a` to satisfy an undefined symbol, and mimalloc's object is linked before
`libc.a`, mimalloc replaces `malloc`/`free`/`calloc`/`realloc`/`aligned_alloc`/
`posix_memalign`/`memalign`/`malloc_usable_size` cleanly — no `-z muldefs`.
`MI_SECURE=OFF`, no debug, Release, and `MI_STATS=OFF` and `MI_PROFILE=OFF`: a
Release build otherwise counts every allocation and free for its statistics and
samples allocations for its profiler, neither of which this image reads. The
build checks mimalloc's own configure output for both, and `BUILD-INFO` records
them (`mimalloc_stats=off`, `mimalloc_profile=off`). `MI_NO_OPT_ARCH=ON` keeps
mimalloc from adding a CPU target of its own. No `MIMALLOC_*` environment
variables are set at runtime.

mimalloc is pinned to **v3.7.1**, and moving it is a change of its own: its
build defaults are read again each time, because a plain Release build is not
the plain allocator (see the options above). The release tarball is pinned by
sha256 (`MIMALLOC_TAG` + `MIMALLOC_SHA256` in the Dockerfile), and the object
is compiled with the same per-target flags as everything else:
`-march=x86-64-v2 -mtune=generic` on amd64, `-march=armv8-a` on arm64.

`/app/BUILD-INFO` records `allocator=mimalloc` (a fact about the build, not an
axis), plus `mimalloc_tag`, `mimalloc_sha256`, `mimalloc_stats` and
`mimalloc_profile`.

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| qBittorrent 5.3.1 | `QBT_VERSION` | by hand |
| libtorrent 1.2.20, 2.1.3 | `LT_VERSION` and each line's patch pair | Renovate moves the default and the matrix; the patch pair is regenerated by hand |
| OpenSSL `openssl-3.5.9` | `OPENSSL_TAG` | Renovate |
| Boost 1.86.0 / 1.92.0 | `BOOST_TAG_LT1_2`, `BOOST_TAG_LT2_1` | Renovate |
| mimalloc v3.7.1 | `MIMALLOC_TAG` + `MIMALLOC_SHA256` | Renovate moves the tag; the checksum is replaced by hand |
| the build script | commit in `QBT_STATIC_SCRIPT_URL` + `QBT_STATIC_SCRIPT_SHA256` | by hand, both together |
| libiconv 1.18 | `ICONV_VERSION` + `ICONV_SHA256` | by hand, both together |
| Alpine 3.24, unrar | `ALPINE_IMAGE`, `UNRAR_IMAGE` by digest | Renovate |
| Alpine packages, Qt | resolved by apk and by the build script | nobody: the image digest records the set |

qBittorrent: change `QBT_VERSION` at the top of the Dockerfile (for example
`5.3.1`) and push. That is the whole change. The image tag, the OCI labels,
`BUILD-INFO` and both check scripts read the version from the Dockerfile through
`hack/versions.sh`, and there are no per-version qBittorrent patch files.

libtorrent: each line is pinned separately. To move a line, change its
`LT_VERSION` — for the 1.2 line that is `1.2.20`, for the 2.1 line `2.1.3` —
and run `apps/qbittorrent/hack/lt-patches.sh <version>`, which regenerates that line's
`patches/libtorrent/<version>/patch` and `base.patch` from the new tag's
`src/settings_pack.cpp` and proves both apply (see
[patches/libtorrent/README.md](../patches/libtorrent/README.md)) before anything is
committed. Adding a third line means its patch pair plus a value in the
`LT_VERSION` case in the Dockerfile and a matrix entry in `qbittorrent-build.yml`;
`hack/versions.sh` accepts a line only when its patch pair is present, so a tag
can never name a libtorrent the build has no defaults for. OpenSSL: change
`OPENSSL_TAG` (it is shared by both lines). mimalloc: change `MIMALLOC_TAG` and
`MIMALLOC_SHA256` together, and re-read its CMake defaults (above). Qt and
Boost: Qt comes from the pinned build script, which takes Qt 6.x, so a 2.1
image's Qt is whatever the pinned script resolves that day; Boost is pinned per
line (`BOOST_TAG_LT1_2`, `BOOST_TAG_LT2_1`) instead, because the script's own
default for 2.x is "the newest release", which would let two builds of one
commit link different Boost releases. Moving to a newer build script means
updating its commit and sha256 together, for both lines.

## Building locally

Requirements: docker with buildx, ~20 GiB of free disk. Every build compiles
natively for its target: build amd64 images on an amd64 host and arm64 images on
an arm64 host, and nothing is emulated.

```sh
# the defaults, and the safe build: base profile, baseline CPU, the
# Dockerfile's libtorrent line. Nothing has to be passed.
docker buildx build --load --platform linux/amd64 \
  -t qbittorrent:5.3.1-lt1.2 apps/qbittorrent

# spelled out, with the same result
docker buildx build --load --platform linux/amd64 \
  --build-arg PROFILE=base --build-arg MARCH=x86-64-v2 \
  -t qbittorrent:5.3.1-lt1.2 \
  apps/qbittorrent

# 10g profile, baseline amd64
docker buildx build --load --platform linux/amd64 \
  --build-arg PROFILE=10g --build-arg MARCH=x86-64-v2 \
  -t qbittorrent:5.3.1-lt1.2-10g \
  apps/qbittorrent

# the same on libtorrent 2.1.3: the line is LT_VERSION, everything else matches
docker buildx build --load --platform linux/amd64 \
  --build-arg LT_VERSION=2.1.3 --build-arg PROFILE=base \
  --build-arg MARCH=x86-64-v2 \
  -t qbittorrent:5.3.1-lt2.1 \
  apps/qbittorrent
docker buildx build --load --platform linux/amd64 \
  --build-arg LT_VERSION=2.1.3 --build-arg PROFILE=10g --build-arg MARCH=x86-64-v2 \
  -t qbittorrent:5.3.1-lt2.1-10g \
  apps/qbittorrent

# arm64 (on an arm64 host)
docker buildx build --load --platform linux/arm64 \
  --build-arg PROFILE=base \
  -t qbittorrent:5.3.1-lt1.2-arm64 \
  apps/qbittorrent
```

The allocator is not an argument: every build links mimalloc. The build is done
by [userdocs/qbittorrent-nox-static](https://github.com/userdocs/qbittorrent-nox-static)
pinned to commit `66a0aa3fd2044dcd2a327670aba35779b0957e34`, and the script
itself is pinned by sha256 in the `ADD --checksum` line. Everything else is
pinned too: qBittorrent `release-5.3.1`, the libtorrent line (`-lt v<LT_VERSION>`,
`v1.2.20` by default), OpenSSL `openssl-3.5.9` (the 3.5 LTS line: Boost's asio
TLS hostname verification does not compile against the opaque `ASN1_STRING` of
OpenSSL 4.x, and the script would otherwise take 4.x), libiconv 1.18 by sha256
(only the 1.2 line uses it), and Alpine 3.24 by digest (a multi-arch index, so
the same pin resolves amd64 and arm64). Patches are copied into the script's
patch tree before the build, so the compile step needs no network access for
patches.

About 10–15 minutes on a 24-thread host. `--build-arg BUILD_JOBS=`
controls parallelism; the default is 16 to stay inside 32 GiB of RAM.

The Dockerfile fails the build if the libtorrent patch did not apply, if the
qBittorrent tree was patched, if the patched source is not the source that was
compiled, or if the compiler was not invoked with the target `-march`. Patch
application is not otherwise fatal in the upstream script, so this check is the
real gate. The build keeps its extracted sources and CMake trees (`-n`) so those
assertions can read them.
