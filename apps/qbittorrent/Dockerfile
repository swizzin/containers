# syntax=docker/dockerfile:1.29
#
# qBittorrent 5.3.1 on libtorrent 1.2.20 or 2.1.3, static musl; README.md has
# the runtime contract, the design notes and the pins.

# The qBittorrent release; a bump is this value alone.
ARG QBT_VERSION=5.3.1

# The libtorrent line, as its exact tag version. Both are built side by side and
# each has its patch pair under patches/libtorrent/<version>/; a line without
# one is a build error.
ARG LT_VERSION=1.2.20

# Not a build arg: every build links mimalloc (pinned below). BUILD-INFO records
# it and hack/verify-binary.sh proves it live at runtime.

# base and 10g differ only in two compile-only defaults
# (send_not_sent_low_watermark, max_peer_recv_buffer_size). base is the default
# so a bare build runs on the smallest box; any other value fails the build.
ARG PROFILE=base

ARG ALPINE_IMAGE=docker.io/library/alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.2.7-ls18@sha256:48c0ce2609bb3c35764956bbd9395e95b177421e3c74b3628c3676029f24f2e0

###############################################################################
# build
###############################################################################
# The build stage runs on the target platform, so each architecture compiles
# natively; another host needs qemu binfmt and runs it emulated.
FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE} AS build

# No defaults: a default here wins over BuildKit's value and takes the wrong branch.
ARG TARGETPLATFORM
ARG TARGETARCH

# amd64 microarchitecture target: x86-64-v2 (baseline) or znver3 (Zen 3+). The
# baseline is the default because a znver3 binary dies with SIGILL elsewhere. It
# is ignored on arm64, which is always armv8-a.
ARG MARCH=x86-64-v2
ARG BUILD_JOBS=16
ARG QBT_VERSION
ARG LT_VERSION
ARG PROFILE
ARG QBT_TAG=release-${QBT_VERSION}
ARG LT_TAG=v${LT_VERSION}

# One OpenSSL pin for both lines: 3.5 is the supported LTS, and the 1.2 line's
# Boost does not compile against OpenSSL 4.x's opaque ASN1_STRING.
ARG OPENSSL_TAG=openssl-3.5.10

# Boost per libtorrent line; the script resolves the newest release for 2.x, so
# without a pin two builds of one commit could link different Boosts.
ARG BOOST_TAG_LT1_2=boost-1.86.0
ARG BOOST_TAG_LT2_1=boost-1.92.0

# userdocs/qbittorrent-nox-static @ 28424098d2ee741bcbb19b3c6c7d2024cb92aa54
ARG QBT_STATIC_SCRIPT_URL=https://raw.githubusercontent.com/userdocs/qbittorrent-nox-static/28424098d2ee741bcbb19b3c6c7d2024cb92aa54/qbittorrent-nox-static.sh
ARG QBT_STATIC_SCRIPT_SHA256=1194a63afaab0d1616d54dc6fe74cff083b90cadcea89d56ab424b17d0125681

# libiconv comes from ftpmirror.gnu.org's redirector, so it is pinned and handed
# to the script's cache; only the 1.2 line builds it, but both fetch it.
ARG ICONV_VERSION=1.18
ARG ICONV_SHA256=3b08f5f4f9b4eb82f151a7040bfd6fe6c6fb922efe4b1659c66ea933276965e8

# The mimalloc pin: a bump re-reads its CMake defaults, because a Release build
# is not the plain allocator (see the stage below).
ARG MIMALLOC_TAG=v3.7.2
ARG MIMALLOC_SHA256=8bc9f820eaf3dad3509d7930d80c40512bc51e04989641f892ee64c46b7ab0d8

SHELL ["/bin/sh", "-c"]
ENV CMAKE_BUILD_PARALLEL_LEVEL=${BUILD_JOBS}

# The four packages the script needs to bootstrap. apk resolves their versions
# from the pinned Alpine branch at build time.
# hadolint ignore=DL3018
RUN apk add --no-cache bash git curl ca-certificates

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

WORKDIR /build

# A bad build axis is an error, not a silent fallback.
RUN case "${PROFILE}" in \
        base|10g) ;; \
        *) printf 'PROFILE must be "base" or "10g", got: %s\n' "${PROFILE}" >&2; exit 1;; \
    esac; \
    case "${LT_VERSION}" in \
        1.2.20|2.1.3) ;; \
        *) printf 'LT_VERSION must be "1.2.20" or "2.1.3", got: %s\n' "${LT_VERSION}" >&2; exit 1;; \
    esac; \
    case "${TARGETARCH}" in \
        amd64|arm64) ;; \
        *) printf 'TARGETARCH must be "amd64" or "arm64", got: %s\n' "${TARGETARCH}" >&2; exit 1;; \
    esac

# Fetched, not copied: COPY cannot read a URL, and --checksum pins it.
# hadolint ignore=DL3020
ADD --checksum=sha256:${QBT_STATIC_SCRIPT_SHA256} \
    ${QBT_STATIC_SCRIPT_URL} \
    /build/qbittorrent-nox-static.sh

COPY patches/ /build/patches/

ADD --checksum=sha256:${ICONV_SHA256} \
    https://ftp.gnu.org/gnu/libiconv/libiconv-${ICONV_VERSION}.tar.gz \
    /build/cache/iconv.tar.gz

ADD --checksum=sha256:${MIMALLOC_SHA256} \
    https://github.com/microsoft/mimalloc/archive/refs/tags/${MIMALLOC_TAG}.tar.gz \
    /build/mimalloc.tar.gz

RUN set -eux; \
    tar -xzf /build/cache/iconv.tar.gz -C /build/cache; \
    mv "/build/cache/libiconv-${ICONV_VERSION}" /build/cache/iconv; \
    rm -f /build/cache/iconv.tar.gz; \
    test -f /build/cache/iconv/configure

# 1. bootstrap creates qbt-build/ and installs the build dependencies.
# 2. The selected line's patch is installed from this repository, so the local
#    patch path wins and nothing is fetched while compiling.
# 3. qBittorrent's patch directory gets a comment-only file: a non-empty url
#    marks the module as locally patched, so its pristine tag is built unpatched.
RUN set -eux; \
    case "${PROFILE}" in \
        base) patch_src="base.patch" ;; \
        10g) patch_src="patch" ;; \
    esac; \
    case "${LT_VERSION}" in \
        1.2.*) boost_tag="${BOOST_TAG_LT1_2}" ;; \
        2.1.*) boost_tag="${BOOST_TAG_LT2_1}" ;; \
        *) printf 'no Boost pin for libtorrent %s\n' "${LT_VERSION}" >&2; exit 1 ;; \
    esac; \
    bash qbittorrent-nox-static.sh -lt "${LT_TAG}" -qt "${QBT_TAG}" -ot "${OPENSSL_TAG}" -bt "${boost_tag}" -bs-a; \
    install -D -m 0644 "/build/patches/libtorrent/${LT_VERSION}/${patch_src}" "/build/qbt-build/patches/libtorrent/${LT_VERSION}/patch"; \
    test -s "/build/qbt-build/patches/libtorrent/${LT_VERSION}/patch"; \
    printf '%s\n' \
        '# qBittorrent is built from its upstream release tag with no patches.' \
        '# A non-empty url file is how qbittorrent-nox-static is told to use its' \
        '# local patch path instead of its remote patch repository; every line' \
        '# here is a comment, so nothing is downloaded and nothing is applied.' \
        > "/build/qbt-build/patches/qbittorrent/${QBT_VERSION}/url"; \
    test -s "/build/qbt-build/patches/qbittorrent/${QBT_VERSION}/url"

# mimalloc compiled to one object for the final link line. MI_LIBC_MUSL selects
# the musl TLS model, MI_OVERRIDE emits the strong allocator symbols, and
# MI_NO_OPT_ARCH keeps mimalloc's own armv8.1-a target off the arm64 baseline.
# MI_STATS and MI_PROFILE are on in a Release build and nothing reads them, so
# both are off and the build checks mimalloc's configure output says so.
RUN set -eux; \
    if [ "${TARGETARCH}" = "arm64" ]; then \
        march=armv8-a; \
        flags="-march=${march} -frecord-gcc-switches"; \
    else \
        march="${MARCH}"; \
        case "${MARCH}" in \
            x86-64*) mtune=generic ;; \
            *) mtune="${MARCH}" ;; \
        esac; \
        flags="-march=${march} -mtune=${mtune} -frecord-gcc-switches"; \
    fi; \
    mkdir -p /build/mimalloc/src /build/mimalloc/build; \
    tar -xzf /build/mimalloc.tar.gz -C /build/mimalloc/src --strip-components=1; \
    rm -f /build/mimalloc.tar.gz; \
    cmake -S /build/mimalloc/src -B /build/mimalloc/build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DMI_OVERRIDE=ON \
        -DMI_BUILD_OBJECT=ON \
        -DMI_BUILD_SHARED=OFF \
        -DMI_BUILD_STATIC=ON \
        -DMI_BUILD_TESTS=OFF \
        -DMI_SECURE=OFF \
        -DMI_DEBUG=OFF \
        -DMI_LIBC_MUSL=ON \
        -DMI_NO_OPT_ARCH=ON \
        -DMI_STATS=OFF \
        -DMI_PROFILE=OFF \
        -DCMAKE_C_FLAGS="${flags}" | tee /build/mimalloc/configure.log; \
    grep -qF 'Disable detailed statistics' /build/mimalloc/configure.log; \
    grep -qF 'Disable profiling' /build/mimalloc/configure.log; \
    cmake --build /build/mimalloc/build; \
    test -s /build/mimalloc/build/mimalloc.o; \
    readelf -p .GCC.command.line /build/mimalloc/build/mimalloc.o > /build/mimalloc/cmdline.txt; \
    grep -qF -- "-march=${march}" /build/mimalloc/cmdline.txt; \
    if awk -v m="-march=${march}" '{ for (i = 1; i <= NF; i++) if ($i ~ /^-march=/ && $i != m) bad = 1 } END { exit !bad }' /build/mimalloc/cmdline.txt; then \
        printf 'mimalloc.o was compiled for another target as well as %s:\n' "${march}" >&2; \
        grep -oE -- '-march=[^ ]+' /build/mimalloc/cmdline.txt >&2; \
        exit 1; \
    fi

# The script appends these to its own flags, so this sets the target for every
# module. LDFLAGS also carries mimalloc.o, which lands before libc.a and so
# replaces musl's malloc cleanly. -frecord-gcc-switches is what
# hack/verify-binary.sh reads back; -n keeps the sources the assertions inspect.
RUN set -eu; \
    if [ "${TARGETARCH}" = "arm64" ]; then \
        flags="-march=armv8-a -frecord-gcc-switches"; \
        ldflags="/build/mimalloc/build/mimalloc.o"; \
    else \
        case "${MARCH}" in \
            x86-64*) mtune=generic ;; \
            *) mtune="${MARCH}" ;; \
        esac; \
        flags="-march=${MARCH} -mtune=${mtune} -frecord-gcc-switches"; \
        ldflags="-march=${MARCH} /build/mimalloc/build/mimalloc.o"; \
    fi; \
    export CFLAGS="${flags}" CXXFLAGS="${flags}" LDFLAGS="${ldflags}"; \
    case "${LT_VERSION}" in \
        1.2.*) boost_tag="${BOOST_TAG_LT1_2}" ;; \
        2.1.*) boost_tag="${BOOST_TAG_LT2_1}" ;; \
        *) printf 'no Boost pin for libtorrent %s\n' "${LT_VERSION}" >&2; exit 1 ;; \
    esac; \
    if ! bash qbittorrent-nox-static.sh -lt "${LT_TAG}" -qt "${QBT_TAG}" -ot "${OPENSSL_TAG}" -bt "${boost_tag}" -cd /build/cache -n all > /build/build.log 2>&1; then \
        echo "=== build failed: tail -n 200 of /build/build.log ==="; \
        tail -n 200 /build/build.log; \
        for log in /build/qbt-build/logs/*.log; do \
            [ -f "${log}" ] || continue; \
            echo "=== ${log} (tail -n 100) ==="; \
            tail -n 100 "${log}"; \
        done; \
        find /build/qbt-build -maxdepth 3 -name config.log | while read -r log; do \
            grep -q 'exit status [1-9]\|error:' "${log}" || continue; \
            echo "=== ${log} (first errors) ==="; \
            grep -n -m 20 -B 3 'error\|exit status [1-9]' "${log}"; \
        done; \
        exit 1; \
    fi; \
    tail -n 20 /build/build.log

# The gate: exactly one libtorrent patch applied, the patched source compiled,
# qBittorrent unpatched, the target flags recorded, and the binary's version and
# allocator present. The script only warns on a failed patch, so this is the check.
RUN set -eux; \
    bin=/build/qbt-build/completed/qbittorrent-nox; \
    test -x "${bin}"; \
    test "$(grep -c 'Patch applied successfully' /build/build.log)" -eq 1; \
    test "$(grep -c 'Applying:' /build/build.log)" -eq 1; \
    test "$(grep -c 'Using local patches method' /build/build.log)" -ge 2; \
    command -v ninja; \
    lt_src=$(echo /build/qbt-build/libtorrent-rasterbar-*/src); \
    case "${PROFILE}" in \
        base) watermark='SET(send_not_sent_low_watermark, 524288, nullptr)'; recvbuf='SET(max_peer_recv_buffer_size, 2 * 1024 * 1024, nullptr)' ;; \
        10g) watermark='SET(send_not_sent_low_watermark, 1024 * 1024, nullptr)'; recvbuf='SET(max_peer_recv_buffer_size, 4 * 1024 * 1024, nullptr)' ;; \
    esac; \
    if [ "${TARGETARCH}" = "arm64" ]; then march="armv8-a"; else march="${MARCH}"; fi; \
    grep -qF 'SET(request_timeout, 20, nullptr)' "${lt_src}/settings_pack.cpp"; \
    grep -qF 'SET(whole_pieces_threshold, 10, nullptr)' "${lt_src}/settings_pack.cpp"; \
    grep -qF "${recvbuf}" "${lt_src}/settings_pack.cpp"; \
    grep -qF 'SET(torrent_connect_boost, 50, nullptr)' "${lt_src}/settings_pack.cpp"; \
    grep -qF 'SET(predictive_piece_announce, 10, nullptr)' "${lt_src}/settings_pack.cpp"; \
    grep -qF "${watermark}" "${lt_src}/settings_pack.cpp"; \
    grep -qF -- "-march=${march}" /build/qbt-build/libtorrent-rasterbar-*/build/CMakeCache.txt; \
    grep -qF -- "-march=${march}" /build/qbt-build/qBittorrent-*/build/CMakeCache.txt; \
    ninja -C "$(echo /build/qbt-build/libtorrent-rasterbar-*/build)" -t commands > /build/ninja-libtorrent.txt; \
    awk -v m="-march=${march}" 'index($0, "settings_pack.cpp.o") && index($0, m) { found = 1 } END { exit !found }' /build/ninja-libtorrent.txt; \
    ninja -C "$(echo /build/qbt-build/qBittorrent-*/build)" -t commands > /build/ninja-qbittorrent.txt; \
    awk -v m="-march=${march}" 'index($0, "sessionimpl.cpp.o") && index($0, m) { found = 1 } END { exit !found }' /build/ninja-qbittorrent.txt; \
    "${bin}" --version > /build/version.txt; \
    grep -qF "v${QBT_VERSION}" /build/version.txt; \
    grep -qF 'mimalloc' "${bin}"; \
    readelf -p .GCC.command.line "${bin}" | grep -qF -- "-march=${march}"

# Provenance for the runtime image and the check scripts.
RUN set -eux; \
    case "${PROFILE}" in \
        base) patch_src="base.patch" ;; \
        10g) patch_src="patch" ;; \
    esac; \
    if [ "${TARGETARCH}" = "arm64" ]; then march="armv8-a"; else march="${MARCH}"; fi; \
    { \
        echo "qbittorrent=${QBT_VERSION}"; \
        echo "qbittorrent_patches=none"; \
        echo "libtorrent=${LT_VERSION}"; \
        echo "profile=${PROFILE}"; \
        echo "arch=${TARGETARCH}"; \
        echo "march=${march}"; \
        echo "build_jobs=${BUILD_JOBS}"; \
        echo "allocator=mimalloc"; \
        echo "libtorrent_patch_sha256=$(sha256sum "/build/patches/libtorrent/${LT_VERSION}/${patch_src}" | cut -d' ' -f1)"; \
        echo "build_script_sha256=${QBT_STATIC_SCRIPT_SHA256}"; \
        echo "mimalloc_tag=${MIMALLOC_TAG}"; \
        echo "mimalloc_sha256=${MIMALLOC_SHA256}"; \
        echo "mimalloc_stats=off"; \
        echo "mimalloc_profile=off"; \
    } > /build/BUILD-INFO; \
    cat /build/BUILD-INFO

###############################################################################
# runtime
###############################################################################
FROM --platform=${TARGETPLATFORM} ${UNRAR_IMAGE} AS unrar

FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE} AS runtime

ARG TARGETPLATFORM
ARG QBT_VERSION
ARG LT_VERSION
# The safe build's values, restated: these defaults are what the OCI description
# says when no build arg is given, so they have to match the build stage's.
ARG MARCH=x86-64-v2

LABEL org.opencontainers.image.source="https://github.com/swizzin/qbittorrent" \
      org.opencontainers.image.licenses="Apache-2.0 AND GPL-3.0-or-later" \
      org.opencontainers.image.version="${QBT_VERSION}" \
      org.opencontainers.image.description="qBittorrent ${QBT_VERSION} on libtorrent ${LT_VERSION}, static musl, compiled for ${MARCH}, linked with mimalloc"

# Runtime tools; apk resolves their versions from the Alpine branch at build time.
# hadolint ignore=DL3018
RUN apk add --no-cache catatonit tzdata ca-certificates bash 7zip

COPY --from=build /build/qbt-build/completed/qbittorrent-nox /app/qbittorrent-nox
COPY --from=build /build/BUILD-INFO /app/BUILD-INFO
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar
COPY conf/qbt-unpack /usr/local/bin/qbt-unpack
COPY conf/entrypoint.sh /entrypoint.sh

RUN set -eux; \
    chown 0:0 /app/qbittorrent-nox /usr/bin/unrar /usr/local/bin/qbt-unpack /entrypoint.sh; \
    chmod 0755 /app/qbittorrent-nox /usr/bin/unrar /usr/local/bin/qbt-unpack /entrypoint.sh; \
    install -d -o 65534 -g 65534 -m 0755 /config

ENV QBT_CONFIRM_LEGAL_NOTICE=1 \
    HOME=/config \
    XDG_CONFIG_HOME=/config \
    XDG_DATA_HOME=/config

USER 65534:65534
WORKDIR /config
VOLUME /config
EXPOSE 8080

ENTRYPOINT ["/usr/bin/catatonit", "--", "/entrypoint.sh"]
