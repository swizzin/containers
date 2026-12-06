# qBittorrent

qBittorrent 5.3.1 built from source on libtorrent 1.2.20 and 2.1.3, statically
linked against musl. It is a drop-in replacement for a `qbittorrent-nox`
container: same binary name, same `/config` layout, same environment variables.

## Tags

| tag pattern | example | moves? | what it is |
|---|---|---|---|
| `latest` | `latest` | yes, every build of the default variant | the default profile on the default libtorrent line (today `lt1.2`) |
| `<variant>` | `lt1.2-10g` | yes, every build of that variant | the latest build of that variant, whatever qBittorrent it carries |
| `<qbt>-<variant>` | `5.3.1-lt1.2-10g` | yes, every build of that variant on that release | the versioned tag |
| `<qbt minor>-<variant>` | `5.3-lt1.2-10g` | yes, every build of that variant on that minor | the minor tag, patch releases included |
| `sha-<12>-<variant>` | `sha-0123456789ab-lt1.2-10g` | no, immutable | this commit's variant (a manifest, or the one image of a znver3 variant) |
| `sha-<12>-<variant>-<arch>` | `sha-0123456789ab-lt2.1-amd64` | no, immutable | one architecture of it, a single image |

### Variants

| variant | suffix | what differs | when to pick it |
|---|---|---|---|
| `lt1.2` | `-lt1.2` (and `latest` today) | libtorrent 1.2.20, default profile, baseline CPU, multi-arch manifest | the smallest box, on the line qBittorrent's 10g images started on |
| `lt1.2-10g` | `-lt1.2-10g` | libtorrent 1.2.20, `10g` profile, baseline CPU, multi-arch manifest | a 10 Gbit box on the 1.2 line |
| `lt1.2-10g-znver3` | `-lt1.2-10g-znver3` | libtorrent 1.2.20, `10g` profile, `znver3` amd64, single image | AMD Zen 3 or newer, on the 1.2 line |
| `lt2.1` | `-lt2.1` | libtorrent 2.1.3, default profile, baseline CPU, multi-arch manifest | the smallest box, on the current libtorrent line |
| `lt2.1-10g` | `-lt2.1-10g` | libtorrent 2.1.3, `10g` profile, baseline CPU, multi-arch manifest | a 10 Gbit box on the 2.1 line |
| `lt2.1-10g-znver3` | `-lt2.1-10g-znver3` | libtorrent 2.1.3, `10g` profile, `znver3` amd64, single image | AMD Zen 3 or newer, on the 2.1 line |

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
image; a tag with no architecture is a multi-arch **manifest** (or, for a
`znver3` variant, its one amd64 image). The per-arch images a manifest is
assembled from are pushed as `<qbt>-<variant>-amd64` and `-arm64`: they are
the manifest's inputs, re-pointed on every push, and not intended for pinning.
No per-arch image carries the minor name: it stands for the manifest over both
architectures, so the job that assembles a manifest is the one that points it.

Tags from before this scheme (`5.3.0-lt1.2.20`, `5.3.0-lt2.1.2-10g`, ...) stay
where they are, but they are no longer pushed: they will not see another build.
The same goes for `lt1.2-10g-znver3-mimalloc`, the tag from when the allocator
was a separate axis: the allocator is not in a tag, so `lt1.2-10g-znver3` is its
successor.

### CPU requirement

- `lt1.2-10g-znver3` and `lt2.1-10g-znver3`: compiled with
  `-march=znver3 -mtune=znver3` — AMD Zen 3 (Ryzen 5000, EPYC 7003) or newer
  (AVX2, BMI2, FMA, VAES, …). **On anything older the binary will die with
  SIGILL.**
- `lt1.2` and `lt1.2-10g` (amd64), and `lt2.1` and `lt2.1-10g` (amd64), which
  includes `latest`: compiled with `-march=x86-64-v2` (SSE4.2, POPCNT, …), the
  baseline that runs on any x86-64 CPU from ~2009 on.
- The arm64 images of both lines: compiled for the `armv8-a` baseline (any
  64-bit ARM server).

`verify-binary.sh` asserts the exact architecture and `-march` of every build:
the ELF machine and the recorded `.GCC.command.line` flags (see
[Verification](#verification)). A `znver3` build must also contain BMI2 and AVX
instructions, which proves its flag took effect. An `x86-64-v2` build is checked
by its flags instead: every recorded `-march` is `x86-64` or `x86-64-v2` and no
switch enables an extension beyond it. Counting instructions cannot prove a
baseline, because OpenSSL's hand-written assembly carries BMI2 and AVX2 paths
that it picks at run time, only on a CPU that has them.

## Running it

```sh
docker run -d \
  --name qbittorrent \
  --read-only --tmpfs /tmp \
  --user 65534:65534 \
  -v /srv/qbittorrent:/config \
  -e QBT_WEBUI_PORT=8080 \
  -e QBT_TORRENTING_PORT=51413 \
  -p 8080:8080 -p 51413:51413 -p 51413:51413/udp \
  ghcr.io/swizzin/qbittorrent:lt1.2
```

| item | value |
|---|---|
| binary | `/app/qbittorrent-nox` (root-owned, 0755) |
| config | `/config/qBittorrent/qBittorrent.conf` |
| `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME` | `/config` |
| user | `65534:65534`; any uid:gid works |
| workdir / volume | `/config` |
| exposed port | `8080` |
| health URL | `GET /` → `200` once the WebUI is up |
| path prefix | `WebUI\RootFolder` in `qBittorrent.conf`; forward the prefix unchanged |
| entrypoint | `/usr/bin/catatonit -- /entrypoint.sh` |

`QBT_CONFIRM_LEGAL_NOTICE=1` is set so a fresh container starts without the
interactive legal notice.

Ports are **not** baked into the image: qBittorrent reads `QBT_WEBUI_PORT` and
`QBT_TORRENTING_PORT` (any command-line option `--foo-bar` has an environment
variable `QBT_FOO_BAR`) and the entrypoint does not override them.

### Paths written

The entrypoint prepares `/config/qBittorrent`: it creates `logs/`, points
`logs/qbittorrent.log` at the container's stdout if that path is free, removes a
lockfile left behind by a killed container, then `exec`s the binary. Nothing is
written outside `/config` and `/tmp`, which is why `--read-only` and any
non-root uid work. Because the binary is static, the image needs no libc, no
Python and no shell tooling at runtime.

No `qBittorrent.conf` is baked into the image and no authentication bypass
(`AuthSubnetWhitelist`, `LocalHostAuth=false`) is configured: provisioning the
first-run configuration is the deploying tool's job.

### What is in the image

- `qbittorrent-nox` 5.3.1, static, stripped, built on libtorrent 1.2.20 or
  2.1.3 (the image's tag and `BUILD-INFO` say which)
- `unrar` 7.23 (from `ghcr.io/linuxserver/unrar`, Alpine build)
- `7zz` 26.01 (Alpine `7zip` package, `7z` is a symlink)
- `unzip` (busybox applet)
- `qbt-unpack` at `/usr/local/bin/qbt-unpack` — post-download archive
  extraction, meant for *Options → Downloads → Run external program on torrent
  completion*: `/usr/local/bin/qbt-unpack "%F"`
- `bash`, `catatonit`, `tzdata`, `ca-certificates`

`/app/BUILD-INFO` records the exact versions (including the libtorrent line),
the CPU target, the profile, the architecture, the allocator, the sha256 of the
build script and the sha256 of the patch the image was built with.

## Configuration

qBittorrent's settings live in `/config/qBittorrent/qBittorrent.conf`, which
qBittorrent creates on first run; the image ships none. The deploying tool
writes the first-run file, including `WebUI\Password_ha1` and the data paths.

The WebUI's port and interface come from `QBT_WEBUI_PORT` and the `WebUI\`
settings; the peer port from `QBT_TORRENTING_PORT` and `Session\Port`.
`WebUI\RootFolder` places the WebUI under a path prefix, forwarded unchanged by
the proxy. `qbt-unpack` is opt-in: point *Run external program on torrent
completion* at it, as above.

## Design notes

### The build matrix

| libtorrent | profile | CPU | arch | variant |
|---|---|---|---|---|
| 1.2.20 | base | baseline | amd64 | `lt1.2` |
| 1.2.20 | base | baseline | arm64 | `lt1.2` |
| 1.2.20 | 10g | baseline | amd64 | `lt1.2-10g` |
| 1.2.20 | 10g | baseline | arm64 | `lt1.2-10g` |
| 1.2.20 | 10g | znver3 | amd64 | `lt1.2-10g-znver3` |
| 2.1.3 | base | baseline | amd64 | `lt2.1` |
| 2.1.3 | base | baseline | arm64 | `lt2.1` |
| 2.1.3 | 10g | baseline | amd64 | `lt2.1-10g` |
| 2.1.3 | 10g | baseline | arm64 | `lt2.1-10g` |
| 2.1.3 | 10g | znver3 | amd64 | `lt2.1-10g-znver3` |

Every one of the ten legs links mimalloc; the profile changes two libtorrent
defaults, never the allocator.

The default and `10g` profiles differ only in two compile-only libtorrent
defaults (`send_not_sent_low_watermark` and `max_peer_recv_buffer_size`); four
other tunings are shared. The two libtorrent lines share that intent but each
has its own patch pair, generated from its own tag. The runtime profiles
(`light`/`1g`/`10g+`) are `qBittorrent.conf` presets, not image axes — they are
not built as tags. See [patches/libtorrent/README.md](patches/libtorrent/README.md).

### Native builds

Every build compiles natively for its target: the build stage runs on the target
platform, so an amd64 image is compiled by an amd64 toolchain and an arm64 image
by an arm64 one. Building arm64 on an amd64 host works only with qemu binfmt
registered, and then the whole compile runs emulated (hours). CI builds every
leg on a runner of the leg's architecture.

The defaults are the safe build on purpose: `base` and `x86-64-v2`, so a bare
`docker build apps/qbittorrent` is an image that runs on any x86-64 CPU from
~2009 on, on the default libtorrent line. The `10g` profile and the `znver3`
target are opt-ins, because each of them is wrong for a box that did not ask
for it.

### Patches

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
[patches/libtorrent/README.md](patches/libtorrent/README.md) for what each patch
does and why, the two values that differ between the profiles, and — for 2.1.3
— why the 2.x disk settings are not in it.

qBittorrent itself is built from the `release-5.3.1` tag **unpatched**. The
build script would otherwise fetch patches for the tag from
userdocs/qbittorrent-nox-static at build time; the Dockerfile puts a
comment-only file in that module's patch directory, which makes the script take
its local (empty) patch path instead. The build asserts that exactly one patch
was applied and that the qBittorrent tree is still the pristine tag.

### Allocator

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
`-march=znver3 -mtune=znver3` on a znver3 build, `-march=x86-64-v2
-mtune=generic` on an amd64 baseline build, `-march=armv8-a` on arm64.

`/app/BUILD-INFO` records `allocator=mimalloc` (a fact about the build, not an
axis), plus `mimalloc_tag`, `mimalloc_sha256`, `mimalloc_stats` and
`mimalloc_profile`.

### Verification

```sh
apps/qbittorrent/hack/verify-binary.sh qbittorrent:5.3.1-lt1.2
apps/qbittorrent/hack/smoke.sh        qbittorrent:5.3.1-lt1.2
```

`verify-binary.sh` inspects the stripped binary: qBittorrent and libtorrent
version strings, absence of gcov/profiling/tcmalloc artefacts, static linkage,
the recorded compiler flags (`.GCC.command.line`, written by
`-frecord-gcc-switches` and preserved through `-s` and LTO), the ELF machine
(asserts amd64 vs arm64 against the build's `arch`), and an instruction census:
BMI2 and AVX instructions must be present in a `znver3` build and absent from an
`x86-64-v2` build. It also checks the image layout, user, entrypoint,
environment and labels. Both scripts read the libtorrent line from
`/app/BUILD-INFO`, so the version string they expect and the patch they compare
against `libtorrent_patch_sha256` are the line the image was actually built on,
not the Dockerfile's default. `BUILD-INFO` also records
`allocator=mimalloc`, and an image that says anything else is refused rather
than inspected. Every image must prove mimalloc is live at runtime, not merely
present: the script runs the binary with `MIMALLOC_VERBOSE=1` (only during the
check) and requires mimalloc's own `mimalloc: process init` output.

`verify-binary.sh` executes the binary, so run it on a host of the image's
architecture (CI does). For an arm64 image on an amd64 host without qemu binfmt,
set `QBT_VERIFY_RUN=0` to fall back to static-only inspection.

`smoke.sh` runs the image with `--read-only`, `--user 1000:1000`, tmpfs `/tmp`
and an empty `/config`, waits for the WebUI on a non-default port, logs in with
the temporary password printed on first start, and checks `/api/v2/app/version`
and `/api/v2/app/buildInfo` through loopback from inside the container. It also
checks that the process is not root, that nothing was written outside `/config`,
and that `unrar`, `7zz`, `unzip` and `qbt-unpack` actually work.

### Verifying a published image

Every image and manifest pushed to `ghcr.io/swizzin/qbittorrent` is signed with
[cosign](https://github.com/sigstore/cosign) in keyless mode: the signature
carries a short-lived certificate from GitHub's OIDC issuer that names this
repository, the workflow that built it and the commit, so there is no long-lived
signing key to hold or leak, and a signature can only have been made by a build
of this project.

```sh
# images built before the repository was renamed
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/qbittorrent/\.github/workflows/(build|image)\.yml@refs/heads/main$' \
  ghcr.io/swizzin/qbittorrent@sha256:<digest>

# images built since
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/swizzin/containers/\.github/workflows/qbittorrent-(build|image)\.yml@refs/heads/main$' \
  ghcr.io/swizzin/qbittorrent@sha256:<digest>
```

Two workflow files appear in that identity, which is not slack: GitHub's OIDC
token names the workflow a job actually ran in, and a variant's per-arch image
is built by the reusable `.github/workflows/qbittorrent-image.yml` while the manifest
assembled from those images is created by `.github/workflows/qbittorrent-build.yml`. Only
`qbittorrent-build.yml` can start either of them, and only on `main` (see "CI"), so the
pattern admits nothing a fork or a pull request could mint.

Verify the digest, not the moving tag: the signature is a claim about an image,
and the moving tags are re-pointed on the next push while the digest keeps
naming the same bytes.

### CI

`.github/workflows/qbittorrent-build.yml` builds and verifies on every push to
`main` and on `workflow_dispatch`, and pushes to `ghcr.io/swizzin/qbittorrent`
only from `main`. It is triggered only by changes under `apps/qbittorrent/` and
by those two workflow files, so another app's release never rebuilds this one. It runs ten variants: five on libtorrent 1.2.20 and five on 2.1.3,
each leg handed to `.github/workflows/qbittorrent-image.yml`, the reusable workflow that
builds, verifies, smoke tests and — on `main` — pushes and signs one variant.
The eight legs that run on GitHub-hosted runners do so in parallel, so a push
waits for the longest build rather than the sum of all ten; the two znver3
legs share the one self-hosted runner and run one at a time (`max-parallel: 1`).
A final job waits for both and assembles the default and `10g` multi-arch
manifests of both lines from the per-arch images. Images are only pushed after
the checks pass.

Where a variant runs follows from its CPU target:

| legs | runner | why |
|---|---|---|
| `lt<lt>-amd64`, `lt<lt>-10g-amd64` (`x86-64-v2`) | `ubuntu-24.04` | the baseline ISA: builds and runs on any x86-64 host |
| `lt<lt>-arm64`, `lt<lt>-10g-arm64` (`armv8-a`) | `ubuntu-24.04-arm` | native arm64: the runtime image and the smoke test are arm64 code, so nothing is emulated |
| `lt1.2.20-10g-znver3`, `lt2.1.3-10g-znver3` | self-hosted, labelled `znver3` | a `znver3` binary dies with SIGILL on any other CPU, so its smoke test needs the target |

Both lines have the same five legs: the two default-profile baselines, the 10g
baseline on amd64 and arm64, and 10g-znver3. Every leg links mimalloc, default
profile and 10g alike.

No job registers qemu binfmt: the handlers are kernel-global, so on a shared
build host that changes the host, not the container. None is needed: every leg
runs on a runner of its own architecture and compiles natively, arm64 included.

A self-hosted runner exports `BUILD_JOBS` to cap compile parallelism, because
its pod is the thing with a CPU and memory limit; anywhere else the workflow
uses the core count, capped at the Dockerfile's default of 16. The workflow
installs `binutils` and `file` for `hack/verify-binary.sh` when they are
missing.

`.github/workflows/pull-request.yml` is the pull-request check, and it never
runs on the self-hosted runner: `pull_request` (never `pull_request_target`),
`contents: read`, no secrets, nothing built and nothing pushed. It runs
actionlint, shellcheck over `hack/*.sh`, `conf/entrypoint.sh` and
`conf/qbt-unpack`, hadolint over the Dockerfile, and the axis and tag scheme
`hack/versions.sh` derives. Everything else has to be checked against a built
image, so `verify-binary.sh` and `smoke.sh` run on `main` only.

`/app/BUILD-INFO` is written from the build itself, and the build's output goes
to a file rather than to the build log: buildx clips its own log at 2 MiB, which
would hide the compiler error that actually failed.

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
[patches/libtorrent/README.md](patches/libtorrent/README.md)) before anything is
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

### Building locally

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

# 10g profile, znver3 amd64
docker buildx build --load --platform linux/amd64 \
  --build-arg PROFILE=10g --build-arg MARCH=znver3 \
  -t qbittorrent:5.3.1-lt1.2-10g-znver3 \
  apps/qbittorrent

# the same on libtorrent 2.1.3: the line is LT_VERSION, everything else matches
docker buildx build --load --platform linux/amd64 \
  --build-arg LT_VERSION=2.1.3 --build-arg PROFILE=base \
  --build-arg MARCH=x86-64-v2 \
  -t qbittorrent:5.3.1-lt2.1 \
  apps/qbittorrent
docker buildx build --load --platform linux/amd64 \
  --build-arg LT_VERSION=2.1.3 --build-arg PROFILE=10g --build-arg MARCH=znver3 \
  -t qbittorrent:5.3.1-lt2.1-10g-znver3 \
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

About 10–15 minutes on a 24-thread Zen 3 host. `--build-arg BUILD_JOBS=`
controls parallelism; the default is 16 to stay inside 32 GiB of RAM.

The Dockerfile fails the build if the libtorrent patch did not apply, if the
qBittorrent tree was patched, if the patched source is not the source that was
compiled, or if the compiler was not invoked with the target `-march`. Patch
application is not otherwise fatal in the upstream script, so this check is the
real gate. The build keeps its extracted sources and CMake trees (`-n`) so those
assertions can read them.

## Third-party and licences

| component | licence | where it comes from |
|---|---|---|
| qBittorrent | GPL-3.0-or-later as a binary (GPL-2.0-or-later source) | the `release-5.3.1` tag |
| libtorrent | BSD-3-Clause | the `v1.2.20` or `v2.1.3` tag |
| OpenSSL | Apache-2.0 | `openssl-3.5.9` |
| Boost | BSL-1.0 | the pinned Boost tags |
| Qt | LGPL-3.0 / GPL | the pinned build script |
| mimalloc | MIT | `v3.7.1` |
| unrar | RARLAB freeware (`LicenseRef-UnRAR`) | `ghcr.io/linuxserver/unrar` |
| Alpine packages | each package's own | the pinned Alpine branch |

**This repository** — the Dockerfile, the CI, the scripts and the libtorrent
patches — is Apache-2.0 (see `LICENSE`). That choice is deliberate: a patch or a
script under a permissive licence can be offered upstream to libtorrent or
qBittorrent, which a copyleft one could not.

**The image is not Apache-2.0**, and its OCI label says so:

```
org.opencontainers.image.licenses="Apache-2.0 AND GPL-3.0-or-later"
```

qBittorrent's `COPYING`, at the `release-5.3.1` tag this image is built from,
is explicit about the difference:

> The qBittorrent source code is licensed under the GNU General Public License,
> version 2 or (at your option) any later version (GPLv2+). However, the binary
> distribution is licensed under GNU General Public License, version 3 or (at
> your option) any later version (GPLv3+), because it contains GPLv3+ assets
> (eg images).

This image is a binary distribution, so GPL-3.0-or-later is what applies to it;
GPLv2+ describes the source you can rebuild. qBittorrent's COPYING also carries
an OpenSSL linking exception, which is what makes linking a statically built
OpenSSL possible at all. libtorrent is BSD-3-Clause, and Qt, OpenSSL, Boost and
zlib are under their own licences.

**Corresponding source**: the upstream release tags — qBittorrent
`release-5.3.1`, libtorrent `v1.2.20` or `v2.1.3` (the line the image was
built on), OpenSSL `openssl-3.5.9` (`OPENSSL_TAG`) and the versions of the rest
that the pinned build script selects — plus that line's directory under
`apps/qbittorrent/patches/libtorrent/` from this repository. Every pin, and the sha256 of the
build script and of the patch the image was built with, is recorded in
`/app/BUILD-INFO` inside the image, so the source can be rebuilt exactly rather
than approximately.

Redistributing the image is redistributing qBittorrent's binary: keep the
notice, and be able to point at that source.

The build itself is [userdocs/qbittorrent-nox-static](https://github.com/userdocs/qbittorrent-nox-static),
which does the heavy lifting: musl toolchain, static Qt, Boost, OpenSSL and
libtorrent. This repository only pins it, adds the libtorrent defaults patches
and packages the result.

## AI disclosure

Built with substantial help from AI coding assistants. The maintainer directs
the design, reviews the work, and is responsible for every commit.
