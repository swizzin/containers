# syntax=docker/dockerfile:1.29
#
# The seedbox's command-line tools; docs/design.md has the runtime
# contract and the design notes, docs/building.md the pins.

# The image's own version, from metadata.yaml; the generic workflows pass it as
# APP_VERSION and the OCI label records it. It is not defaulted.
ARG APP_VERSION

ARG ALPINE_IMAGE=docker.io/library/alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.3.2-ls19@sha256:9f1d78bb7c2439ae5938f73c294b17dbc2b9f61b8260eae91bd0a004c1de2198

# mkbrr, the torrent creator/inspector/editor. Its release archives are per
# architecture with two naming patterns, so both are pinned and TARGETARCH picks.
ARG MKBRR_VERSION=1.30.0
ARG MKBRR_LINUX_X86_64_SHA256=d64d3783b1cd3c7a493aef33b26fa9ee623217cad373c084b6916909a3d5bf09
ARG MKBRR_LINUX_ARM64_SHA256=b522e60b2b304b3d77d6131ac4e586699422ff203d9349f0b75a2e685ad3cf3d

# par2cmdline-turbo, the multithreaded par2; Alpine's package is the
# single-threaded line.
ARG PAR2_VERSION=1.5.0
ARG PAR2_SHA256=035584144d3ac3b08fb5d7d4b844f60cf97404b6469f6aed7d9b9430a25bef0e

# pyrosimple's dependencies resolve from PyPI within the ranges it declares.
ARG PYROSIMPLE_VERSION=2.14.2

###############################################################################
# mkbrr
###############################################################################
FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE} AS mkbrr

ARG TARGETARCH
ARG MKBRR_VERSION
ARG MKBRR_LINUX_X86_64_SHA256
ARG MKBRR_LINUX_ARM64_SHA256

# Both release archives are pinned; the build stage keeps the one TARGETARCH
# names. `ADD --checksum` is what ties the download to its sha256.
# hadolint ignore=DL3020
ADD --checksum=sha256:${MKBRR_LINUX_X86_64_SHA256} \
    https://github.com/autobrr/mkbrr/releases/download/v${MKBRR_VERSION}/mkbrr_${MKBRR_VERSION}_linux_x86_64.tar.gz \
    /tmp/x86_64.tar.gz
# hadolint ignore=DL3020
ADD --checksum=sha256:${MKBRR_LINUX_ARM64_SHA256} \
    https://github.com/autobrr/mkbrr/releases/download/v${MKBRR_VERSION}/mkbrr_${MKBRR_VERSION}_linux_arm64.tar.gz \
    /tmp/arm64.tar.gz

RUN set -eux; \
    case "${TARGETARCH}" in \
        amd64) asset=x86_64 ;; \
        arm64) asset=arm64 ;; \
        *) printf 'TARGETARCH must be "amd64" or "arm64", got: %s\n' "${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    mkdir -p /out; \
    tar -xzf "/tmp/${asset}.tar.gz" -C /out mkbrr; \
    chmod 0755 /out/mkbrr; \
    /out/mkbrr version > /tmp/version.txt; \
    grep -qF "mkbrr version: ${MKBRR_VERSION}" /tmp/version.txt

###############################################################################
# par2cmdline-turbo
###############################################################################
FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE} AS par2

ARG PAR2_VERSION
ARG PAR2_SHA256

# A build-only toolchain, not in the runtime image; apk resolves its versions.
# hadolint ignore=DL3018
RUN apk add --no-cache g++ make

# hadolint ignore=DL3020
ADD --checksum=sha256:${PAR2_SHA256} \
    https://github.com/animetosho/par2cmdline-turbo/releases/download/v${PAR2_VERSION}/par2cmdline-turbo-${PAR2_VERSION}.tar.xz \
    /tmp/par2cmdline-turbo.tar.xz

WORKDIR /build

# The tarball's generated autotools files are older than its configure.ac, so
# make would regenerate them; one past timestamp keeps it from trying.
RUN set -eux; \
    tar -xJf /tmp/par2cmdline-turbo.tar.xz --strip-components=1; \
    find . -exec touch -t 202001010000 {} +; \
    ./configure --prefix=/usr/local; \
    make -j"$(nproc)"; \
    make install DESTDIR=/out; \
    ./par2 --version > /tmp/version.txt; \
    grep -qF "par2cmdline-turbo version ${PAR2_VERSION}" /tmp/version.txt

###############################################################################
# runtime
###############################################################################
FROM --platform=${TARGETPLATFORM} ${UNRAR_IMAGE} AS unrar

FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE}

ARG APP_VERSION
ARG PYROSIMPLE_VERSION

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="Apache-2.0 AND GPL-2.0-only AND GPL-3.0-or-later AND MIT AND PSF-2.0 AND LicenseRef-UnRAR" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Toolbox ${APP_VERSION}: seedbox command-line tools for torrents, media, archives, transfer and inspection"

# Package versions are not pinned: the pinned Alpine branch supplies them, with
# its security fixes, at build time. libstdc++ and libgcc carry par2's C++
# runtime, tini is PID 1, and nss_wrapper gives OpenSSH a passwd entry.
# hadolint ignore=DL3018
RUN test -n "${APP_VERSION}"; \
    apk add --no-cache \
        bash tini tmux git nano vim less file tree fd ripgrep jq yq-go \
        sqlite ncdu htop btop python3 curl wget openssh-client-default \
        nss_wrapper rsync lftp aria2 rclone unzip 7zip zstd xz flac sox ffmpeg \
        mkvtoolnix mediainfo imagemagick libstdc++ libgcc \
        ca-certificates tzdata

COPY --from=mkbrr /out/mkbrr /usr/local/bin/mkbrr
COPY --from=par2 /out/usr/local/bin/ /usr/local/bin/
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar

# pyrosimple in its own venv (a package would fight Alpine's Python); every
# command is linked into /usr/local/bin, beside the wrapper that gives the RPC
# commands RTORRENT_RPC_URL.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

COPY patches/ /tmp/patches/

# hadolint ignore=DL3018
RUN set -eux; \
    python3 -m venv /opt/pyrosimple; \
    /opt/pyrosimple/bin/pip install --no-cache-dir --disable-pip-version-check \
        "pyrosimple==${PYROSIMPLE_VERSION}"; \
    apk add --no-cache --virtual .pyrosimple-patch patch; \
    patch -d /opt/pyrosimple/lib/python*/site-packages -p1 \
        -i /tmp/patches/pyrosimple-default-directory.patch; \
    apk del .pyrosimple-patch; \
    rm -rf /tmp/patches; \
    /opt/pyrosimple/bin/rtcontrol --version > /tmp/version.txt; \
    grep -qF "${PYROSIMPLE_VERSION}" /tmp/version.txt; \
    for tool in rtcontrol rtxmlrpc; do \
        ln -s pyrosimple-rpc "/usr/local/bin/${tool}"; \
    done; \
    for tool in lstor chtor mktor pyroadmin; do \
        ln -s "/opt/pyrosimple/bin/${tool}" "/usr/local/bin/${tool}"; \
    done

COPY conf/toolbox-help /usr/local/bin/toolbox-help
COPY conf/pyrosimple-rpc /usr/local/bin/pyrosimple-rpc
COPY conf/openssh-nss /usr/local/bin/openssh-nss
COPY conf/pyrosimple.conf.example /opt/pyrosimple/config.example.toml
COPY conf/toolbox-motd.sh /etc/profile.d/toolbox-motd.sh
COPY conf/umask.sh /etc/profile.d/umask.sh

RUN set -eux; \
    chmod 0755 /usr/local/bin/toolbox-help /usr/local/bin/pyrosimple-rpc /usr/local/bin/openssh-nss; \
    chmod 0644 /etc/profile.d/toolbox-motd.sh /etc/profile.d/umask.sh /opt/pyrosimple/config.example.toml; \
    chmod 0755 /usr/bin/unrar /usr/local/bin/mkbrr; \
    for tool in ssh scp sftp ssh-keygen; do \
        ln -s openssh-nss "/usr/local/bin/${tool}"; \
    done; \
    install -d -o 65534 -g 65534 -m 0755 /data /home/toolbox

# HOME is a writable directory: the chart mounts an emptyDir over it and a bare
# `docker run` uses this one. /data is the data claim's mount point.
ENV HOME=/home/toolbox

USER 65534:65534
WORKDIR /data

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["bash", "-l"]
