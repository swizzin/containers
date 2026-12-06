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
# The build is parameterised by RTORRENT_VERSION and LIBTORRENT_VERSION so an
# older pair can be backfilled later, but only the latest pair is built here.
# The ruTorrent version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).

ARG DEBIAN_IMAGE=docker.io/library/debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

FROM ${DEBIAN_IMAGE} AS build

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
# itself, so the HTTP tracker resolves asynchronously rather than in
# libcurl's threaded resolver.
ARG CARES_VERSION=1.34.9
ARG CARES_SHA256=9364b70a12eb59a06830fb488d9357f90100dff0d98b23ea3593a183d43e6f2f
ARG CURL_VERSION=8.23.0
ARG CURL_SHA256=e3de77cfa6367083c776a26647fc9f633b538c06c3baa73d931a252ac8f72b49

# The two programs ruTorrent's create and dump plugins run, from source and
# pinned the same way. mktorrent needs OpenSSL's SHA1 and pthreads; DumpTorrent
# is CMake and its scrapec.c wants <sys/time.h> on a current glibc, which the
# C flag supplies.
ARG MKTORRENT_VERSION=1.1
ARG MKTORRENT_SHA256=d0f47500192605d01b5a2569c605e51ed319f557d24cfcbcb23a26d51d6138c9
ARG DUMPTORRENT_VERSION=1.7.0
ARG DUMPTORRENT_SHA256=0550782467b7e30c1b342196605b1d1476809c8508333faab1dc5ba46a933362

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

# DB-IP Lite City (CC BY 4.0, keyless). The month names the file and the
# sha256 is its gzip; a newer month is a manual pin bump, because a URL that
# means "latest" cannot be checksummed and Renovate cannot compute a sha256.
ARG DBIP_MONTH=2026-12
ARG DBIP_SHA256=9d04994aff5295a26485012de9ef78510b62d2855f23b770f6934235afc12ae4

# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential pkg-config cmake ca-certificates \
        libssl-dev zlib1g-dev libnghttp2-dev libbrotli-dev libzstd-dev \
        libpsl-dev libidn2-dev; \
    rm -rf /var/lib/apt/lists/*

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

WORKDIR /tmp/cares
RUN set -eux; \
    ./configure --prefix=/usr/local --disable-static CFLAGS="-O2 -pipe"; \
    make -j"$(nproc)"; \
    make install; \
    ldconfig

# Static is off and HTTP/2, brotli and zstd stay on, so the library has the
# features Debian's has; c-ares replaces the threaded resolver. The CA bundle
# and path are the runtime image's.
WORKDIR /tmp/curl
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure \
        --prefix=/usr/local --enable-shared --disable-static \
        --enable-ares=/usr/local --enable-versioned-symbols --with-openssl \
        --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
        --with-ca-path=/etc/ssl/certs \
        --with-nghttp2 --with-brotli --with-zstd --with-libpsl --with-libidn2; \
    make -j"$(nproc)"; \
    make install; \
    ldconfig

ADD --checksum=sha256:${LIBTORRENT_SHA256} \
    https://github.com/rakshasa/rtorrent/releases/download/v${LIBTORRENT_VERSION}/libtorrent-${LIBTORRENT_VERSION}.tar.gz \
    /tmp/libtorrent.tar.gz
ADD --checksum=sha256:${RTORRENT_SHA256} \
    https://github.com/rakshasa/rtorrent/releases/download/v${RTORRENT_VERSION}/rtorrent-${RTORRENT_VERSION}.tar.gz \
    /tmp/rtorrent.tar.gz

RUN set -eux; \
    mkdir -p /tmp/libtorrent /tmp/rtorrent; \
    tar -xzf /tmp/libtorrent.tar.gz --strip-components=1 -C /tmp/libtorrent; \
    tar -xzf /tmp/rtorrent.tar.gz --strip-components=1 -C /tmp/rtorrent

# -O2 with LTO and no -march, so the same flags build amd64 and arm64. At
# 0.16.29 there is no --enable-aligned: upstream removed the alignment option
# with the old 32-bit address-space code.
WORKDIR /tmp/libtorrent
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure --prefix=/usr/local \
        CFLAGS="-O2 -flto -pipe" CXXFLAGS="-O2 -flto -pipe"; \
    make -j"$(nproc)"; \
    make install; \
    ldconfig

# rTorrent's own configure reads libtorrent through pkg-config, so the library
# above is installed first. `--without-ncurses` is the headless build and needs
# `system.daemon.set = true` in the rc.
WORKDIR /tmp/rtorrent
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure --prefix=/usr/local \
        --without-ncurses --with-xmlrpc-tinyxml2 \
        CFLAGS="-O2 -flto -pipe" CXXFLAGS="-O2 -flto -pipe"; \
    make -j"$(nproc)"; \
    make install; \
    strip /usr/local/bin/rtorrent; \
    find /usr/local/lib -maxdepth 1 -name 'libtorrent.so.*' -type f -exec strip --strip-unneeded {} +

ADD --checksum=sha256:${MKTORRENT_SHA256} \
    https://github.com/pobrn/mktorrent/archive/refs/tags/v${MKTORRENT_VERSION}.tar.gz \
    /tmp/mktorrent.tar.gz
ADD --checksum=sha256:${DUMPTORRENT_SHA256} \
    https://github.com/tomcdj71/dumptorrent/archive/refs/tags/v${DUMPTORRENT_VERSION}.tar.gz \
    /tmp/dumptorrent.tar.gz

RUN set -eux; \
    mkdir -p /tmp/mktorrent /tmp/dumptorrent; \
    tar -xzf /tmp/mktorrent.tar.gz --strip-components=1 -C /tmp/mktorrent; \
    tar -xzf /tmp/dumptorrent.tar.gz --strip-components=1 -C /tmp/dumptorrent

WORKDIR /tmp/mktorrent
RUN set -eux; \
    make -j"$(nproc)" USE_PTHREADS=1 USE_OPENSSL=1; \
    make install

WORKDIR /tmp/dumptorrent
RUN set -eux; \
    cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="-include sys/time.h" .; \
    cmake --build build -j"$(nproc)"; \
    install -m 0755 build/dumptorrent build/scrapec /usr/local/bin/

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
    https://download.db-ip.com/free/dbip-city-lite-${DBIP_MONTH}.mmdb.gz \
    /tmp/dbip.mmdb.gz

# Each archive's top directory is its repository name and version, so strip it
# and name the theme by the folder ruTorrent should show in its picker.
RUN set -eux; \
    mkdir -p /tmp/themes/dracula /tmp/themes/modernui /tmp/themes/material3 \
        /tmp/themes/quickbox /tmp/themes/fixdate /tmp/dbip; \
    tar -xzf /tmp/dracula.tar.gz --strip-components=1 -C /tmp/themes/dracula; \
    tar -xzf /tmp/modernui.tar.gz --strip-components=1 -C /tmp/themes/modernui; \
    tar -xzf /tmp/material3.tar.gz --strip-components=1 -C /tmp/themes/material3; \
    tar -xzf /tmp/quickbox.tar.gz --strip-components=1 -C /tmp/themes/quickbox; \
    tar -xzf /tmp/fixdate.tar.gz --strip-components=1 -C /tmp/themes/fixdate; \
    gzip -dc /tmp/dbip.mmdb.gz > /tmp/dbip/dbip-city-lite.mmdb

FROM ${DEBIAN_IMAGE}

ARG APP_VERSION
ARG RTORRENT_VERSION=0.16.29
ARG RUTORRENT_SHA256=94cdf527d6702ea361ad398a343a4c97240e3432836a50a94649699323cca7c9

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="rTorrent ${RTORRENT_VERSION} with ruTorrent ${APP_VERSION}"

ENV HOME=/config

# tini is PID 1 and rTorrent's child. PHP is the distro's 8.4 (fpm and cli share
# it), with the extensions ruTorrent asks for: json and pcre are built in;
# curl, mbstring and simplexml are the recommended set its plugins use.
# mediainfo, ffmpeg, sox, unzip, 7zip and pgrep are the programs the bundled
# plugins call. No unrar: it is non-free and the unpack plugin simply refuses
# rar archives (README). `ps` comes with pgrep.
# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        tini ca-certificates curl gzip procps \
        php8.4-cli php8.4-fpm php8.4-curl php8.4-mbstring php8.4-xml \
        php8.4-sqlite3 \
        mediainfo ffmpeg sox unzip 7zip \
        libcurl4t64 libssl3t64 zlib1g; \
    rm -rf /var/lib/apt/lists/*

COPY --from=build /usr/local/bin/rtorrent /usr/local/bin/rtorrent
COPY --from=build /usr/local/bin/mktorrent /usr/local/bin/mktorrent
COPY --from=build /usr/local/bin/dumptorrent /usr/local/bin/dumptorrent
COPY --from=build /usr/local/bin/scrapec /usr/local/bin/scrapec
COPY --from=build /usr/local/lib/libtorrent.so* /usr/local/lib/
# The c-ares build of libcurl, which rTorrent and libtorrent link and PHP's
# curl extension loads (the soname is libcurl.so.4 like the distro's).
COPY --from=build /usr/local/lib/libcurl.so.4* /usr/local/lib/
COPY --from=build /usr/local/lib/libcares.so.2* /usr/local/lib/

# A stable name for each program the chart and the rc name: Debian's PHP
# binary carries its version in its name, and a chart command must not.
RUN set -eux; \
    ldconfig; \
    ln -s /usr/bin/php8.4 /usr/local/bin/php; \
    ln -s /usr/sbin/php-fpm8.4 /usr/local/bin/php-fpm

ADD --checksum=sha256:${RUTORRENT_SHA256} \
    https://github.com/Novik/ruTorrent/archive/refs/tags/v${APP_VERSION}.tar.gz \
    /tmp/rutorrent.tar.gz

# The tree is read-only at runtime: everything ruTorrent writes goes under
# /config, which conf/config.local.php points at (README).
# A user's plugin permissions and per-user plugin configs live under /config,
# so they survive an image update and a fresh copy of the tree. The conf/users
# link is absolute and a `cp -a` of the tree keeps it (README).
RUN set -eux; \
    mkdir -p /app/rutorrent; \
    tar -xzf /tmp/rutorrent.tar.gz --strip-components=1 -C /app/rutorrent; \
    rm -f /tmp/rutorrent.tar.gz; \
    rm -rf /app/rutorrent/conf/users; \
    ln -s /config/rutorrent/users /app/rutorrent/conf/users

COPY rutorrent.local.php /app/rutorrent/conf/config.local.php
COPY plugins.ini /app/rutorrent/conf/plugins.ini
COPY create-conf.local.php /app/rutorrent/plugins/create/conf.local.php
COPY dump-conf.local.php /app/rutorrent/plugins/dump/conf.local.php
COPY geoip-conf.local.php /app/rutorrent/plugins/geoip/conf.local.php
COPY --from=build /tmp/themes/dracula/Dracula/ /app/rutorrent/plugins/theme/themes/Dracula/
COPY --from=build /tmp/themes/dracula/LICENSE /app/rutorrent/plugins/theme/themes/Dracula/LICENSE
COPY --from=build /tmp/themes/modernui/themes/ModernUI/ /app/rutorrent/plugins/theme/themes/ModernUI/
COPY --from=build /tmp/themes/modernui/themes/ModernUI-Light/ /app/rutorrent/plugins/theme/themes/ModernUI-Light/
COPY --from=build /tmp/themes/modernui/LICENSE /app/rutorrent/plugins/theme/themes/ModernUI/LICENSE
COPY --from=build /tmp/themes/modernui/LICENSE /app/rutorrent/plugins/theme/themes/ModernUI-Light/LICENSE
COPY --from=build /tmp/themes/material3/ /app/rutorrent/plugins/theme/themes/Material3/
COPY --from=build /tmp/themes/quickbox/ /app/rutorrent/plugins/theme/themes/club-QuickBox/
COPY --from=build /tmp/themes/fixdate/fixdate/ /app/rutorrent/plugins/fixdate/
COPY --from=build /tmp/themes/fixdate/LICENSE /app/rutorrent/plugins/fixdate/LICENSE
COPY --from=build /tmp/dbip/dbip-city-lite.mmdb /app/rutorrent/plugins/geoip/data/dbip-city-lite.mmdb
COPY rtorrent.rc.example /app/rtorrent.rc.example
COPY php-fpm.conf /etc/php/8.4/fpm/php-fpm.conf
COPY www.conf /etc/php/8.4/fpm/pool.d/www.conf
COPY php.ini /etc/php/8.4/cli/conf.d/99-s5n.ini
COPY php.ini /etc/php/8.4/fpm/conf.d/99-s5n.ini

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

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/rtorrent"]
CMD ["-n", "-o", "import=/app/rtorrent.rc.example"]
