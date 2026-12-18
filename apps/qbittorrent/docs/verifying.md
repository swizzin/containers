# Verification and CI

What every build is checked for, how to verify a published image, and what CI runs.

## Verification

```sh
apps/qbittorrent/hack/verify-binary.sh qbittorrent:<version>-lt1.2
apps/qbittorrent/hack/smoke.sh        qbittorrent:<version>-lt1.2
```

`verify-binary.sh` inspects the stripped binary: qBittorrent and libtorrent
version strings, absence of gcov/profiling/tcmalloc artefacts, static linkage,
the recorded compiler flags (`.GCC.command.line`, written by
`-frecord-gcc-switches` and preserved through `-s` and LTO), the ELF machine
(asserts amd64 vs arm64 against the build's `arch`), and, on amd64, that every
recorded `-march` is at most `x86-64-v2`. It also checks the image layout, user,
entrypoint, environment and labels. Both scripts read the libtorrent line from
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

## Verifying a published image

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

## CI

`.github/workflows/qbittorrent-build.yml` builds and verifies on every push to
`main` and on `workflow_dispatch`, and pushes to `ghcr.io/swizzin/qbittorrent`
only from `main`. It is triggered only by changes under `apps/qbittorrent/` and
by those two workflow files, so another app's release never rebuilds this one.
It runs eight variants: four on libtorrent 1.2 and four on 2.1, each leg
handed to `.github/workflows/qbittorrent-image.yml`, the reusable workflow that
builds, verifies, smoke tests and — on `main` — pushes and signs one variant.
Every leg runs on a GitHub-hosted runner and they all run in parallel, so a push
waits for the longest build rather than the sum of all eight. A final job waits
for them and assembles the default and `10g` multi-arch manifests of both lines
from the per-arch images. Images are only pushed after the checks pass.

Where a variant runs follows from its CPU target:

| legs | runner | why |
|---|---|---|
| `lt<lt>-amd64`, `lt<lt>-10g-amd64` (`x86-64-v2`) | a GitHub-hosted amd64 runner | the baseline ISA: builds and runs on any x86-64 host |
| `lt<lt>-arm64`, `lt<lt>-10g-arm64` (`armv8-a`) | a GitHub-hosted arm64 runner | native arm64: the runtime image and the smoke test are arm64 code, so nothing is emulated |

Both lines have the same four legs: the default profile and the `10g` profile,
each on amd64 and arm64. Every leg links mimalloc, default profile and 10g
alike.

No job registers qemu binfmt: the handlers are kernel-global, so on a shared
build host that changes the host, not the container. None is needed: every leg
runs on a runner of its own architecture and compiles natively, arm64 included.

The workflow caps compile parallelism at the runner's core count, and at the
Dockerfile's default of 16. It installs `binutils` and `file` for
`hack/verify-binary.sh` when they are missing.

`.github/workflows/pull-request.yml` is the pull-request check, and every step
of it runs on a GitHub-hosted runner: `pull_request` (never
`pull_request_target`), `contents: read`, no secrets, nothing built and nothing
pushed. It runs actionlint, shellcheck over `hack/*.sh`, `conf/entrypoint.sh`
and `conf/qbt-unpack`, hadolint over the Dockerfile, and the axis and tag scheme
`hack/versions.sh` derives. Everything else has to be checked against a built
image, so `verify-binary.sh` and `smoke.sh` run on `main` only.

`/app/BUILD-INFO` is written from the build itself, and the build's output goes
to a file rather than to the build log: buildx clips its own log at 2 MiB, which
would hide the compiler error that actually failed.
