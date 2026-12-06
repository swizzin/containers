# syntax=docker/dockerfile:1.7
#
# rTorrent with ruTorrent: one image, two containers.
#
# rTorrent runs the daemon; the same image runs PHP-FPM for ruTorrent when the
# chart overrides the command. One image, not two, because ruTorrent's
# rTorrent-side plugins make rTorrent run `php` on ruTorrent's own scripts
# (autotools, ratio, scheduler, _task, create), and a second PHP of another
# version would be a second PHP for the same files. The web server is a third
# container from nginxinc/nginx-unprivileged; its configuration belongs to the
# chart.
#
# Alpine, for the runtime as much as the build: the image is the daemon, PHP
# and the plugins, and a slim variant that leaves out the two large media tools.
# rTorrent, libtorrent, c-ares, curl and mktorrent are built here on musl.
#
# rTorrent and rakshasa's libtorrent are built from the release tarballs of one
# release pair, pinned by version and by the sha256 of each tarball. libtorrent
# carries UDNS for DHT and UDP-tracker lookups; libcurl, which carries the HTTP
# tracker and RSS paths, is built here against c-ares so both DNS paths are
# asynchronous. The pair's XML-RPC comes from the tinyxml2 copy rTorrent
# carries (`--with-xmlrpc-tinyxml2`), so there is no xmlrpc-c. rTorrent is
# compiled `--without-ncurses`: the display is a stub and `system.daemon.set =
# true` keeps the process in the foreground, which is what a container needs.
#
# libtorrent is installed as a shared library rather than linked into the
# binary: that is how its build is configured upstream (static is disabled),
# and copying one .so into the runtime stage keeps the rTorrent binary small.
#
# mimalloc v3.5.4 is built as an object and put first on rTorrent's link, so
# the executable's malloc wins for the whole process, libtorrent included. PHP
# does not get it.
#
# The build is parameterised by RTORRENT_VERSION and LIBTORRENT_VERSION so an
# older pair can be backfilled later, but only the latest pair is built here.
# The ruTorrent version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).

ARG ALPINE_IMAGE=docker.io/library/alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf
# mkbrr is Go, and its go.mod asks for a newer Go than Alpine's package, so it
# is built in the upstream toolchain image, pinned by digest.
ARG GOLANG_IMAGE=docker.io/library/golang:1.27-alpine@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280
# The one unrar every image here carries: qBittorrent copies the same digest.
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.2.7-ls18@sha256:48c0ce2609bb3c35764956bbd9395e95b177421e3c74b3628c3676029f24f2e0

# mkbrr, the create plugin's default torrent builder, built from the release's
# source. A global ARG because the Go stage and the build stage both read it.
ARG MKBRR_VERSION=1.30.0
ARG MKBRR_SHA256=da0749fb88753bd65750f9ddbca6d3894c191b8fba7526833cf81b17f04c08f8

FROM ${ALPINE_IMAGE} AS build

# The release pair. The rTorrent release publishes both tarballs, each named
# for its own version; with the pair at the same version a bump is two versions
# and three sha256s, and Renovate's pull request carries the versions alone
# because it cannot compute the sha256s (README). For an older pair the
# libtorrent URL becomes rakshasa/libtorrent's archive at that tag.
ARG RTORRENT_VERSION=0.16.29
ARG RTORRENT_SHA256=baaa11030634bae737659f0ba55b62cba19e9cb3da48654b45eb295e14ea5d51
ARG LIBTORRENT_VERSION=0.16.29
ARG LIBTORRENT_SHA256=6e920be2d548d1b4a57221566d7297c656812f1ffade38f0e633d05a3fc12583

# libcurl's two dependencies for the tracker path: c-ares for DNS and curl
# itself, so the HTTP tracker resolves asynchronously.
ARG CARES_VERSION=1.34.9
ARG CARES_SHA256=9364b70a12eb59a06830fb488d9357f90100dff0d98b23ea3593a183d43e6f2f
ARG CURL_VERSION=8.23.0
ARG CURL_SHA256=e3de77cfa6367083c776a26647fc9f633b538c06c3baa73d931a252ac8f72b49

# The create plugin's torrent builders: mkbrr (the default) and mktorrent
# (the fallback). DumpTorrent is not here: its v1.7.0 tag carries no LICENSE
# file, so the image does not redistribute it and the dump plugin stays off.
ARG MKTORRENT_VERSION=1.1
ARG MKTORRENT_SHA256=d0f47500192605d01b5a2569c605e51ed319f557d24cfcbcb23a26d51d6138c9
# mimalloc, linked into rTorrent as an object so every allocation in the
# process (libtorrent included) goes through it. The pin is qBittorrent's, and
# one Renovate group moves both images. The object is built with the same
# -O2/-flto flags as the daemon; MI_NO_OPT_ARCH keeps mimalloc's own
# armv8.1-a target out of an armv8-a image. MI_STATS and MI_PROFILE are off:
# nothing reads either, and the build fails unless mimalloc's configure output
# says so.
ARG MIMALLOC_TAG=v3.7.1
ARG MIMALLOC_SHA256=8bc9f820eaf3dad3509d7930d80c40512bc51e04989641f892ee64c46b7ab0d8

# Extra link flags for rTorrent's own link, after the mimalloc object.
ARG TORRENT_LDFLAGS=""

# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache \
        build-base pkgconf ca-certificates \
        openssl-dev zlib-dev nghttp2-dev brotli-dev zstd-dev \
        libpsl-dev libidn2-dev linux-headers cmake samurai

ADD --checksum=sha256:${CARES_SHA256} \
    https://github.com/c-ares/c-ares/releases/download/v${CARES_VERSION}/c-ares-${CARES_VERSION}.tar.gz \
    /tmp/cares.tar.gz
ADD --checksum=sha256:${CURL_SHA256} \
    https://curl.se/download/curl-${CURL_VERSION}.tar.gz \
    /tmp/curl.tar.gz

RUN set -eux; \
    mkdir -p /tmp/cares /tmp/curl; \
    tar -xzf /tmp/cares.tar.gz --strip-components=1 -C /tmp/cares; \
    tar -xzf /tmp/curl.tar.gz --strip-components=1 -C /tmp/curl

# musl's loader searches /usr/local/lib, so no ldconfig is needed here or at
# runtime.
WORKDIR /tmp/cares
RUN set -eux; \
    ./configure --prefix=/usr/local --disable-static CFLAGS="-O2 -pipe"; \
    make -j"$(nproc)"; \
    make install

# Static is off and HTTP/2, brotli and zstd stay on, so the library has the
# features the distro's has; c-ares replaces the threaded resolver. musl has no
# symbol versioning, so no version script is asked for.
WORKDIR /tmp/curl
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure \
        --prefix=/usr/local --enable-shared --disable-static \
        --enable-ares=/usr/local --with-openssl \
        --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
        --with-ca-path=/etc/ssl/certs \
        --with-nghttp2 --with-brotli --with-zstd --with-libpsl --with-libidn2; \
    make -j"$(nproc)"; \
    make install

ADD --checksum=sha256:${MIMALLOC_SHA256} \
    https://github.com/microsoft/mimalloc/archive/refs/tags/${MIMALLOC_TAG}.tar.gz \
    /tmp/mimalloc.tar.gz
ADD --checksum=sha256:${LIBTORRENT_SHA256} \
    https://github.com/rakshasa/rtorrent/releases/download/v${LIBTORRENT_VERSION}/libtorrent-${LIBTORRENT_VERSION}.tar.gz \
    /tmp/libtorrent.tar.gz
ADD --checksum=sha256:${RTORRENT_SHA256} \
    https://github.com/rakshasa/rtorrent/releases/download/v${RTORRENT_VERSION}/rtorrent-${RTORRENT_VERSION}.tar.gz \
    /tmp/rtorrent.tar.gz

RUN set -eux; \
    mkdir -p /tmp/mimalloc/src /tmp/mimalloc/build /tmp/libtorrent /tmp/rtorrent; \
    tar -xzf /tmp/mimalloc.tar.gz --strip-components=1 -C /tmp/mimalloc/src; \
    tar -xzf /tmp/libtorrent.tar.gz --strip-components=1 -C /tmp/libtorrent; \
    tar -xzf /tmp/rtorrent.tar.gz --strip-components=1 -C /tmp/rtorrent

# The object, not a library: it goes first on rTorrent's link line so the
# executable defines malloc for the whole process, libtorrent.so included.
RUN set -eux; \
    cmake -S /tmp/mimalloc/src -B /tmp/mimalloc/build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release -DMI_OVERRIDE=ON -DMI_BUILD_OBJECT=ON \
        -DMI_BUILD_SHARED=OFF -DMI_BUILD_STATIC=ON -DMI_BUILD_TESTS=OFF \
        -DMI_LIBC_MUSL=ON -DMI_SECURE=OFF -DMI_DEBUG=OFF -DMI_NO_OPT_ARCH=ON \
        -DMI_STATS=OFF -DMI_PROFILE=OFF \
        -DCMAKE_C_FLAGS="-O2 -flto -pipe -frecord-gcc-switches" \
        > /tmp/mimalloc/configure.log 2>&1; \
    cat /tmp/mimalloc/configure.log; \
    grep -qF 'Disable detailed statistics' /tmp/mimalloc/configure.log; \
    grep -qF 'Disable profiling' /tmp/mimalloc/configure.log; \
    cmake --build /tmp/mimalloc/build; \
    test -s /tmp/mimalloc/build/mimalloc.o

# -O2 with LTO and no -march, so the same flags build amd64 and arm64. At
# 0.16.29 there is no --enable-aligned: upstream removed the alignment option
# with the old 32-bit address-space code. TORRENT_LDFLAGS is where an allocator
# object would join the link.
WORKDIR /tmp/libtorrent
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure --prefix=/usr/local \
        CFLAGS="-O2 -flto -pipe" CXXFLAGS="-O2 -flto -pipe"; \
    make -j"$(nproc)"; \
    make install

# rTorrent's own configure reads libtorrent through pkg-config, so the library
# above is installed first. `--without-ncurses` is the headless build and needs
# `system.daemon.set = true` in the rc. mimalloc.o first, then any extra flag.
WORKDIR /tmp/rtorrent
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure --prefix=/usr/local \
        --without-ncurses --with-xmlrpc-tinyxml2 \
        LDFLAGS="/tmp/mimalloc/build/mimalloc.o ${TORRENT_LDFLAGS}" \
        CFLAGS="-O2 -flto -pipe" CXXFLAGS="-O2 -flto -pipe"; \
    make -j"$(nproc)"; \
    make install; \
    strip /usr/local/bin/rtorrent; \
    find /usr/local/lib -maxdepth 1 -name 'libtorrent.so.*' -type f -exec strip --strip-unneeded {} +

ADD --checksum=sha256:${MKTORRENT_SHA256} \
    https://github.com/pobrn/mktorrent/archive/refs/tags/v${MKTORRENT_VERSION}.tar.gz \
    /tmp/mktorrent.tar.gz

RUN set -eux; \
    mkdir -p /tmp/mktorrent; \
    tar -xzf /tmp/mktorrent.tar.gz --strip-components=1 -C /tmp/mktorrent

WORKDIR /tmp/mktorrent
RUN set -eux; \
    make -j"$(nproc)" USE_PTHREADS=1 USE_OPENSSL=1; \
    make install

# The ruTorrent tree, its extras and the GeoIP database. Kept apart from the
# compiled stage so a tree bump does not invalidate the build.
FROM ${ALPINE_IMAGE} AS rutorrent

ARG APP_VERSION
ARG RUTORRENT_SHA256=94cdf527d6702ea361ad398a343a4c97240e3432836a50a94649699323cca7c9

# ruTorrent's extra themes and the one third-party plugin, each pinned by
# version and archive sha256. Their licences are in README.md's table.
ARG DRACULA_VERSION=0.4.2
ARG DRACULA_SHA256=12479c8cf986a752dfad61d139331b96b79678600d78f9c2e7342204af402eb3
ARG MODERNUI_VERSION=1.0.2
ARG MODERNUI_SHA256=47cbf16e1326e45386e51aa52230374c445c2f67ed480321f421519542095a0b
ARG MATERIAL3_VERSION=1.0.0
ARG MATERIAL3_SHA256=87b5e20e6792ecd16fbc40f19cd5ba738f6e09f9bce3fe52ea09a2cb5a526763
ARG QUICKBOX_VERSION=2.7.2
ARG QUICKBOX_SHA256=2b65a4e737020343bdd11de0489ecbd980f12ed1e55d8f325ac92d9b9d8f2b24
ARG FIXDATE_VERSION=0.1.0
ARG FIXDATE_SHA256=c2ff51e6cbcb56380486368f81c057de8f60d3ccd1460c0e640cfd874d9a8721

# DB-IP Lite Country (CC BY 4.0, keyless). The month names the file and the
# sha256 is its gzip; a newer month is a manual pin bump, because a URL that
# means "latest" cannot be checksummed and Renovate cannot compute a sha256.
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

# Each archive's top directory is its repository name and version, so strip it
# and name the theme by the folder ruTorrent should show in its picker. The one
# patch lets the core geoip plugin read the Country database it ships.
RUN set -eux; \
    mkdir -p /out /themes/dracula /themes/modernui /themes/material3 \
        /themes/quickbox /themes/fixdate /dbip; \
    tar -xzf /tmp/rutorrent.tar.gz --strip-components=1 -C /out; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-geoip-country.patch; \
    patch -d /out -p1 -i /tmp/patches/rutorrent-create-mkbrr.patch; \
    chmod 0755 /out/plugins/create/mkbrr.sh; \
    tar -xzf /tmp/dracula.tar.gz --strip-components=1 -C /themes/dracula; \
    tar -xzf /tmp/modernui.tar.gz --strip-components=1 -C /themes/modernui; \
    tar -xzf /tmp/material3.tar.gz --strip-components=1 -C /themes/material3; \
    tar -xzf /tmp/quickbox.tar.gz --strip-components=1 -C /themes/quickbox; \
    tar -xzf /tmp/fixdate.tar.gz --strip-components=1 -C /themes/fixdate; \
    gzip -dc /tmp/dbip.mmdb.gz > /dbip/dbip-country-lite.mmdb; \
    rm -f /tmp/*.tar.gz /tmp/dbip.mmdb.gz; \
    rm -rf /tmp/patches

# mkbrr: a static Go binary (CGO off), built from the release's source at the
# version pinned above. Its go.sum pins the modules; the stage's image digest
# pins the toolchain.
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

# RARLAB's unrar, from the same pinned image qBittorrent uses. Its Alpine build
# is static, so it runs here as it is.
FROM --platform=${TARGETPLATFORM} ${UNRAR_IMAGE} AS unrar

FROM ${ALPINE_IMAGE}

ARG APP_VERSION
ARG RTORRENT_VERSION=0.16.29
# "slim" (the default) leaves out the two large media tools; "full" adds
# ffmpeg and sox for the screenshots and spectrogram plugins.
ARG IMAGE_VARIANT=slim

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="rTorrent ${RTORRENT_VERSION} with ruTorrent ${APP_VERSION} (${IMAGE_VARIANT})"

ENV HOME=/config

# tini is PID 1 and rTorrent's child. PHP is Alpine's 8.4 (fpm and cli share
# it), with the extensions ruTorrent asks for: json and pcre are built in;
# curl, mbstring, xml, simplexml and sqlite3 are the recommended set its
# plugins use, with phar for the bundled GeoIP reader. mediainfo, unzip, 7zip
# and pgrep are the programs the bundled plugins call; unrar comes from the
# image above. ffmpeg and sox are the -full variant's.
# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache \
        tini ca-certificates curl gzip procps \
        php84 php84-fpm php84-curl php84-mbstring php84-xml php84-simplexml \
        php84-sqlite3 php84-session php84-phar php84-ctype php84-openssl \
        mediainfo unzip 7zip \
        libstdc++ openssl zlib nghttp2-libs brotli-libs zstd-libs libpsl libidn2; \
    if [ "${IMAGE_VARIANT}" = "full" ]; then \
        apk add --no-cache ffmpeg sox; \
    fi

COPY --from=build /usr/local/bin/rtorrent /usr/local/bin/rtorrent
COPY --from=build /usr/local/bin/mktorrent /usr/local/bin/mktorrent
COPY --from=mkbrr /out/mkbrr /usr/local/bin/mkbrr
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar
COPY --from=build /usr/local/lib/libtorrent.so* /usr/local/lib/
# The c-ares build of libcurl, which rTorrent and libtorrent link and PHP's
# curl extension loads (the soname is libcurl.so.4 like the distro's).
COPY --from=build /usr/local/lib/libcurl.so.4* /usr/local/lib/
COPY --from=build /usr/local/lib/libcares.so.2* /usr/local/lib/

# A stable name for each program the chart and the rc name: Alpine's PHP
# binaries carry the version in their names, and a chart command must not.
RUN set -eux; \
    ln -s /usr/bin/php84 /usr/local/bin/php; \
    ln -s /usr/sbin/php-fpm84 /usr/local/bin/php-fpm

COPY --from=rutorrent /out /app/rutorrent
# A user's plugin permissions and per-user plugin configs live under /config,
# so they survive an image update and a fresh copy of the tree. The conf/users
# link is absolute and a `cp -a` of the tree keeps it (README).
RUN set -eux; \
    rm -rf /app/rutorrent/conf/users; \
    ln -s /config/rutorrent/users /app/rutorrent/conf/users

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

COPY rutorrent.local.php /app/rutorrent/conf/config.local.php
COPY plugins.ini /app/rutorrent/conf/plugins.ini
COPY create-conf.local.php /app/rutorrent/plugins/create/conf.local.php
COPY geoip-conf.local.php /app/rutorrent/plugins/geoip/conf.local.php
COPY unpack-conf.local.php /app/rutorrent/plugins/unpack/conf.local.php
COPY rtorrent.rc.example /app/rtorrent.rc.example
COPY php-fpm.conf /etc/php84/php-fpm.conf
COPY www.conf /etc/php84/php-fpm.d/www.conf
COPY php.ini /etc/php84/conf.d/99-s5n.ini

# The two sockets live in emptyDir mounts in the pod; the image supplies
# writable directories so a bare run works as its default user too.
RUN set -eux; \
    install -d -o 65534 -g 65534 -m 0755 /config /run/rtorrent /run/php

RUN test -n "${APP_VERSION}"

USER 65534:65534
WORKDIR /config
VOLUME /config
# rTorrent's peer port; the rc and the chart set the same one. The web port is
# the chart's nginx container, not this one.
EXPOSE 51413/tcp 51413/udp

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/rtorrent"]
CMD ["-n", "-o", "import=/app/rtorrent.rc.example"]
