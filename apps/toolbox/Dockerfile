# syntax=docker/dockerfile:1.7
#
# Toolbox: the command-line tools a person wants at a shell on the box.
#
# Not a service. There is no port, no daemon, no configuration and no
# supervisor: PID 1 is tini and the default command is a login shell. The
# deploying tool runs it as a throwaway pod, mounts the data claim at /data and
# a writable empty directory at $HOME, and deletes the pod when the shell
# exits.
#
# Alpine by digest, and each tool from the Alpine package that has one. Four do
# not (or the package is too old): mkbrr and par2cmdline-turbo from their GitHub
# releases pinned by version and sha256, pyrosimple from PyPI in a venv under
# /opt, and unrar copied from ghcr.io/linuxserver/unrar at the same digest
# apps/qbittorrent uses, so every image here carries one unrar.
#
# The image runs as any uid:gid with a read-only root filesystem: /data (the
# mount), $HOME and /tmp are the writable paths, and nothing else is written.

# The image's own version, from metadata.yaml: the generic workflows read it
# there and pass it as APP_VERSION, and the OCI label records it. It is not
# defaulted, so a hand build passes it too (README).
ARG APP_VERSION

ARG ALPINE_IMAGE=docker.io/library/alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.2.7-ls18@sha256:48c0ce2609bb3c35764956bbd9395e95b177421e3c74b3628c3676029f24f2e0

# mkbrr, the torrent creator/inspector/editor. A static Go binary; its release
# archive is per architecture and the two names do not follow one pattern
# (x86_64 and arm64), so both are pinned and the right one is picked by
# TARGETARCH.
ARG MKBRR_VERSION=1.30.0
ARG MKBRR_LINUX_X86_64_SHA256=d64d3783b1cd3c7a493aef33b26fa9ee623217cad373c084b6916909a3d5bf09
ARG MKBRR_LINUX_ARM64_SHA256=b522e60b2b304b3d77d6131ac4e586699422ff203d9349f0b75a2e685ad3cf3d

# par2cmdline-turbo, the multithreaded par2. Alpine's par2cmdline package is
# the single-threaded line, so this is built from the release source.
ARG PAR2_VERSION=1.5.0
ARG PAR2_SHA256=035584144d3ac3b08fb5d7d4b844f60cf97404b6469f6aed7d9b9430a25bef0e

# pyrosimple (rtcontrol and the rest of the rTorrent tooling), from PyPI. Its
# dependencies resolve from PyPI at build time within the ranges the release
# declares; the image's digest records the set a build got.
ARG PYROSIMPLE_VERSION=2.14.2

###############################################################################
# mkbrr
###############################################################################
FROM --platform=${TARGETPLATFORM} ${ALPINE_IMAGE} AS mkbrr

ARG TARGETARCH
ARG MKBRR_VERSION
ARG MKBRR_LINUX_X86_64_SHA256
ARG MKBRR_LINUX_ARM64_SHA256

# Both release archives are pinned and verified; the build stage keeps only the
# one TARGETARCH names. --checksum is what ties the download to the sha256
# above, and COPY cannot read a URL, so this is ADD.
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

# The toolchain is this stage's only and is not in the runtime image. Package
# versions are not pinned: apk takes them from the pinned Alpine release
# branch's index, and the image's digest records the set a build got.
# hadolint ignore=DL3018
RUN apk add --no-cache g++ make

# hadolint ignore=DL3020
ADD --checksum=sha256:${PAR2_SHA256} \
    https://github.com/animetosho/par2cmdline-turbo/releases/download/v${PAR2_VERSION}/par2cmdline-turbo-${PAR2_VERSION}.tar.xz \
    /tmp/par2cmdline-turbo.tar.xz

WORKDIR /build

# The release tarball's generated autotools files are older than its
# configure.ac, so make would try to run aclocal/autoheader, which are not
# installed and are not needed: the generated files are complete. Giving every
# extracted file one timestamp in the past keeps make from regenerating them,
# and configure's own clock check needs them older than the files it creates.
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

# The tool set. Package versions are not pinned: the pinned Alpine release
# branch supplies them at build time, so a build takes that branch's security
# fixes, and the pushed image's digest records the exact set.
#
# ffmpeg/ffprobe, mkvtoolnix, sox, flac and imagemagick are the media group;
# 7zip, unzip, zstd and xz the archive group; rclone, rsync, lftp, aria2, curl,
# wget and openssh-client-default transfer; jq, yq-go, sqlite, ncdu, htop,
# btop, tree, fd, ripgrep, file and less inspect; bash, tmux, git, nano, vim
# and python3 are the shell. libstdc++ and libgcc carry par2cmdline-turbo's C++
# runtime; tini is PID 1; nss_wrapper gives the OpenSSH tools a passwd entry for
# the uid the container runs as (openssh-nss).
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

# The tools that do not come from a package manager: pyrosimple in its own venv
# (a distribution package would fight Alpine's Python), the help text and the
# login banner, and the wrappers. Every pyrosimple command is reachable by name
# from /usr/local/bin, beside the wrapper that gives the two RPC commands the
# rTorrent URL from RTORRENT_RPC_URL, so a login shell that resets PATH still
# finds them.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN set -eux; \
    python3 -m venv /opt/pyrosimple; \
    /opt/pyrosimple/bin/pip install --no-cache-dir --disable-pip-version-check \
        "pyrosimple==${PYROSIMPLE_VERSION}"; \
    /opt/pyrosimple/bin/rtcontrol --version > /tmp/version.txt; \
    grep -qF "${PYROSIMPLE_VERSION}" /tmp/version.txt; \
    for tool in rtcontrol rtxmlrpc; do \
        ln -s pyrosimple-rpc "/usr/local/bin/${tool}"; \
    done; \
    for tool in lstor chtor mktor pyroadmin; do \
        ln -s "/opt/pyrosimple/bin/${tool}" "/usr/local/bin/${tool}"; \
    done

COPY toolbox-help /usr/local/bin/toolbox-help
COPY pyrosimple-rpc /usr/local/bin/pyrosimple-rpc
COPY openssh-nss /usr/local/bin/openssh-nss
COPY pyrosimple.conf.example /opt/pyrosimple/config.example.toml
COPY toolbox-motd.sh /etc/profile.d/toolbox-motd.sh

RUN set -eux; \
    chmod 0755 /usr/local/bin/toolbox-help /usr/local/bin/pyrosimple-rpc /usr/local/bin/openssh-nss; \
    chmod 0644 /etc/profile.d/toolbox-motd.sh /opt/pyrosimple/config.example.toml; \
    chmod 0755 /usr/bin/unrar /usr/local/bin/mkbrr; \
    for tool in ssh scp sftp ssh-keygen; do \
        ln -s openssh-nss "/usr/local/bin/${tool}"; \
    done; \
    install -d -o 65534 -g 65534 -m 0755 /data /home/toolbox

# HOME is a writable directory: the chart mounts an emptyDir over it, and a bare
# `docker run` gets this one inside the container's writable layer. /data is the
# data claim's mount point; the chart mounts it, and the image writes nothing
# there by itself.
ENV HOME=/home/toolbox

USER 65534:65534
WORKDIR /data

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["bash", "-l"]
