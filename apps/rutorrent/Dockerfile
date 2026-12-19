# syntax=docker/dockerfile:1.29

# ruTorrent, its plugins and the programs they run, on Alpine with PHP 8.4. The
# tree is served by php-fpm from /srv/rutorrent, a volume the chart populates
# with /usr/local/bin/rutorrent-tree at pod start; the daemon half of the pod is
# the separate apps/rtorrent image.

ARG ALPINE_IMAGE=docker.io/library/alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
# mkbrr is Go, and its go.mod asks for a newer Go than Alpine's package.
ARG GOLANG_IMAGE=docker.io/library/golang:1.27-alpine@sha256:116c17d8c68fa18fe4d06e6701246279c4640780f2b45d91282fa33b3bc8e3b1
# The one unrar every image here carries: qBittorrent copies the same digest.
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.2.7-ls18@sha256:48c0ce2609bb3c35764956bbd9395e95b177421e3c74b3628c3676029f24f2e0

# mkbrr, the create plugin's default torrent builder, built from source.
ARG MKBRR_VERSION=1.30.0
ARG MKBRR_SHA256=da0749fb88753bd65750f9ddbca6d3894c191b8fba7526833cf81b17f04c08f8

# mktorrent, the create plugin's documented fallback, built from source.
ARG MKTORRENT_VERSION=1.1
ARG MKTORRENT_SHA256=d0f47500192605d01b5a2569c605e51ed319f557d24cfcbcb23a26d51d6138c9

FROM ${ALPINE_IMAGE} AS rutorrent

ARG APP_VERSION
ARG RUTORRENT_SHA256=b857f6a1628e18081e91792af662fa543579242d24d4a0f1a79af9ecb1c6b7bd

# ruTorrent's extra themes and the one third-party plugin, each pinned by
# version and archive sha256; licences are in README.md.
ARG DRACULA_VERSION=0.4.2
ARG DRACULA_SHA256=12479c8cf986a752dfad61d139331b96b79678600d78f9c2e7342204af402eb3
ARG MODERNUI_VERSION=1.0.3
ARG MODERNUI_SHA256=a3482f5bbe139d4a7c6e5235868f32942b3af956a0bad2b54ae5e2f6f93e560e
ARG MATERIAL3_VERSION=1.0.0
ARG MATERIAL3_SHA256=87b5e20e6792ecd16fbc40f19cd5ba738f6e09f9bce3fe52ea09a2cb5a526763
ARG QUICKBOX_VERSION=2.7.2
ARG QUICKBOX_SHA256=2b65a4e737020343bdd11de0489ecbd980f12ed1e55d8f325ac92d9b9d8f2b24
ARG FIXDATE_VERSION=0.1.0
ARG FIXDATE_SHA256=c2ff51e6cbcb56380486368f81c057de8f60d3ccd1460c0e640cfd874d9a8721

# DB-IP Lite Country (CC BY 4.0, keyless). A URL that means "latest" cannot be
# checksummed, so the month is a hand-bumped pin.
ARG DBIP_MONTH=2026-12
ARG DBIP_SHA256=377db6bea7629904eace4bfc84291d1bf9008bc05c71a1b24af2ffa37b10c521

# hadolint ignore=DL3018
RUN apk add --no-cache tar gzip patch

ADD --checksum=sha256:${RUTORRENT_SHA256} \
    https://github.com/Novik/ruTorrent/archive/refs/tags/v${APP_VERSION}.tar.gz \
    /tmp/rutorrent.tar.gz
ADD --checksum=sha256:${DRACULA_SHA256} \
    https://github.com/dracula/rutorrent/archive/refs/tags/v${DRACULA_VERSION}.tar.gz \
    /tmp/dracula.tar.gz
ADD --checksum=sha256:${MODERNUI_SHA256} \
    https://github.com/blu3bird23/ruTorrent-ModernUI/archive/refs/tags/${MODERNUI_VERSION}.tar.gz \
    /tmp/modernui.tar.gz
ADD --checksum=sha256:${MATERIAL3_SHA256} \
    https://github.com/sheriffmarley/ruTorrent-Material3/archive/refs/tags/v${MATERIAL3_VERSION}.tar.gz \
    /tmp/material3.tar.gz
ADD --checksum=sha256:${QUICKBOX_SHA256} \
    https://github.com/QuickBox/club-QuickBox/archive/refs/tags/v${QUICKBOX_VERSION}.tar.gz \
    /tmp/quickbox.tar.gz
ADD --checksum=sha256:${FIXDATE_SHA256} \
    https://github.com/noctuum/rutorrent-plugin-fixdate/archive/refs/tags/v${FIXDATE_VERSION}.tar.gz \
    /tmp/fixdate.tar.gz
ADD --checksum=sha256:${DBIP_SHA256} \
    https://download.db-ip.com/free/dbip-country-lite-${DBIP_MONTH}.mmdb.gz \
    /tmp/dbip.mmdb.gz

COPY patches/ /tmp/patches/

# Each archive's top directory is its repository name and version; the theme is
# renamed to the folder ruTorrent shows in its picker.
RUN set -eux; \
    mkdir -p /out /themes/dracula /themes/modernui /themes/material3 \
        /themes/quickbox /themes/fixdate /dbip; \
    tar -xzf /tmp/rutorrent.tar.gz --strip-components=1 -C /out; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-geoip-country.patch; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-create-mkbrr.patch; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-task-run-as-web.patch; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-default-directory.patch; \
    chmod 0755 /out/plugins/create/mkbrr.sh; \
    tar -xzf /tmp/dracula.tar.gz --strip-components=1 -C /themes/dracula; \
    tar -xzf /tmp/modernui.tar.gz --strip-components=1 -C /themes/modernui; \
    tar -xzf /tmp/material3.tar.gz --strip-components=1 -C /themes/material3; \
    tar -xzf /tmp/quickbox.tar.gz --strip-components=1 -C /themes/quickbox; \
    tar -xzf /tmp/fixdate.tar.gz --strip-components=1 -C /themes/fixdate; \
    gzip -dc /tmp/dbip.mmdb.gz > /dbip/dbip-country-lite.mmdb; \
    rm -f /tmp/*.tar.gz /tmp/dbip.mmdb.gz; \
    rm -rf /tmp/patches

# A static Go binary, built from the release's source at the pinned version.
FROM ${GOLANG_IMAGE} AS mkbrr

ARG MKBRR_VERSION
ARG MKBRR_SHA256

ADD --checksum=sha256:${MKBRR_SHA256} \
    https://github.com/autobrr/mkbrr/archive/refs/tags/v${MKBRR_VERSION}.tar.gz \
    /tmp/mkbrr.tar.gz

WORKDIR /src
RUN set -eux; \
    mkdir -p /src /out; \
    tar -xzf /tmp/mkbrr.tar.gz --strip-components=1 -C /src; \
    CGO_ENABLED=0 go build -trimpath \
        -ldflags "-s -w -X main.version=v${MKBRR_VERSION}" \
        -o /out/mkbrr .

# RARLAB's unrar from the same pinned image qBittorrent uses; its Alpine build
# is static.
FROM --platform=${TARGETPLATFORM} ${UNRAR_IMAGE} AS unrar

FROM ${ALPINE_IMAGE} AS mktorrent

ARG MKTORRENT_VERSION
ARG MKTORRENT_SHA256

# hadolint ignore=DL3018
RUN apk add --no-cache build-base openssl-dev

ADD --checksum=sha256:${MKTORRENT_SHA256} \
    https://github.com/pobrn/mktorrent/archive/refs/tags/v${MKTORRENT_VERSION}.tar.gz \
    /tmp/mktorrent.tar.gz

WORKDIR /src
RUN set -eux; \
    tar -xzf /tmp/mktorrent.tar.gz --strip-components=1 -C /src; \
    make -j"$(nproc)" USE_PTHREADS=1 USE_OPENSSL=1; \
    make install

FROM ${ALPINE_IMAGE}

ARG APP_VERSION
# "slim" (the default) leaves out the two large media tools; "full" adds
# ffmpeg and sox for the screenshots and spectrogram plugins.
ARG IMAGE_VARIANT=slim

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="ruTorrent ${APP_VERSION} (${IMAGE_VARIANT})"

ENV HOME=/config \
    TZ=UTC

# php-fpm serves the tree; the CLI is what the task runner and the plugin
# scripts execute. The extensions are the set ruTorrent's plugins ask for.
# mediainfo, unzip, 7zip and pgrep are programs the bundled plugins call.
# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache \
        ca-certificates curl gzip procps tzdata \
        php84 php84-fpm php84-curl php84-mbstring php84-xml php84-simplexml \
        php84-sqlite3 php84-session php84-phar php84-ctype php84-openssl \
        mediainfo unzip 7zip; \
    if [ "${IMAGE_VARIANT}" = "full" ]; then \
        apk add --no-cache ffmpeg sox; \
    fi

COPY --from=rutorrent /out /app/rutorrent
COPY --from=rutorrent /themes/dracula/Dracula/ /app/rutorrent/plugins/theme/themes/Dracula/
COPY --from=rutorrent /themes/dracula/LICENSE /app/rutorrent/plugins/theme/themes/Dracula/LICENSE
COPY --from=rutorrent /themes/modernui/themes/ModernUI/ /app/rutorrent/plugins/theme/themes/ModernUI/
COPY --from=rutorrent /themes/modernui/themes/ModernUI-Light/ /app/rutorrent/plugins/theme/themes/ModernUI-Light/
COPY --from=rutorrent /themes/modernui/LICENSE /app/rutorrent/plugins/theme/themes/ModernUI/LICENSE
COPY --from=rutorrent /themes/modernui/LICENSE /app/rutorrent/plugins/theme/themes/ModernUI-Light/LICENSE
COPY --from=rutorrent /themes/material3/ /app/rutorrent/plugins/theme/themes/Material3/
COPY --from=rutorrent /themes/quickbox/ /app/rutorrent/plugins/theme/themes/club-QuickBox/
COPY --from=rutorrent /themes/fixdate/fixdate/ /app/rutorrent/plugins/fixdate/
COPY --from=rutorrent /themes/fixdate/LICENSE /app/rutorrent/plugins/fixdate/LICENSE
COPY --from=rutorrent /dbip/dbip-country-lite.mmdb /app/rutorrent/plugins/geoip/data/dbip-country-lite.mmdb

COPY --from=mkbrr /out/mkbrr /usr/local/bin/mkbrr
COPY --from=mktorrent /usr/local/bin/mktorrent /usr/local/bin/mktorrent
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar

# A stable name for each program the plugins name: Alpine's PHP binaries carry
# the version.
RUN set -eux; \
    ln -s /usr/bin/php84 /usr/local/bin/php; \
    ln -s /usr/sbin/php-fpm84 /usr/local/bin/php-fpm

# A user's plugin permissions and per-user plugin configs live under /config,
# so a fresh copy of the tree keeps them. The conf/users link is absolute and
# `cp -R` keeps it.
RUN set -eux; \
    rm -rf /app/rutorrent/conf/users; \
    ln -s /config/rutorrent/users /app/rutorrent/conf/users

COPY conf/rutorrent.local.php /app/rutorrent/conf/config.local.php
COPY conf/plugins.ini /app/rutorrent/conf/plugins.ini
COPY conf/create-conf.local.php /app/rutorrent/plugins/create/conf.local.php
COPY conf/geoip-conf.local.php /app/rutorrent/plugins/geoip/conf.local.php
COPY conf/unpack-conf.local.php /app/rutorrent/plugins/unpack/conf.local.php
COPY conf/rutorrent-tree /usr/local/bin/rutorrent-tree
COPY --chmod=0755 conf/with-umask /usr/local/bin/with-umask
COPY conf/php-fpm.conf /etc/php84/php-fpm.conf
COPY conf/www.conf /etc/php84/php-fpm.d/www.conf
COPY conf/php.ini /etc/php84/conf.d/99-s5n.ini

RUN set -eux; \
    test -n "${APP_VERSION}"; \
    chmod 0755 /usr/local/bin/rutorrent-tree; \
    install -d -o 65534 -g 65534 -m 0755 /config /run/php

USER 65534:65534
WORKDIR /config
VOLUME /config

# php-fpm is the container's process; the chart overrides the command to run the
# tree script in an init container.
ENTRYPOINT ["/usr/local/bin/with-umask", "/usr/local/bin/php-fpm"]
CMD ["--nodaemonize"]
