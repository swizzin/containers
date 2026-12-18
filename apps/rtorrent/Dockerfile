# syntax=docker/dockerfile:1.29

# rTorrent on rakshasa's libtorrent, built from the release pair on Alpine and
# run headless under tini. The web tier is the separate apps/rutorrent image.

ARG ALPINE_IMAGE=docker.io/library/alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

FROM ${ALPINE_IMAGE} AS build

# The release pair. Both tarballs come from the rTorrent release; a bump is two
# versions and two hand-replaced sha256s (README, "Pins and updating").
ARG RTORRENT_VERSION=0.16.30
ARG RTORRENT_SHA256=baaa11030634bae737659f0ba55b62cba19e9cb3da48654b45eb295e14ea5d51
ARG LIBTORRENT_VERSION=0.16.30
ARG LIBTORRENT_SHA256=6e920be2d548d1b4a57221566d7297c656812f1ffade38f0e633d05a3fc12583

# libcurl against c-ares, so the HTTP tracker and RSS paths resolve
# asynchronously; libtorrent carries UDNS for DHT and UDP trackers.
ARG CARES_VERSION=1.34.9
ARG CARES_SHA256=9364b70a12eb59a06830fb488d9357f90100dff0d98b23ea3593a183d43e6f2f
ARG CURL_VERSION=8.24.0
ARG CURL_SHA256=879678355aba249bff88332d297dae28c606dbd435720faa52d166c2abf15ef4

# mimalloc as an object, linked first so every allocation in rTorrent (and in
# libtorrent.so) goes through it. The pin is qBittorrent's.
ARG MIMALLOC_TAG=v3.7.2
ARG MIMALLOC_SHA256=17dc88504eeb6afd06608fb3ee9ded73e1b482a8a606fbccf195a0fd3200b7eb

# Extra flags for rTorrent's own link, after the mimalloc object.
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

# musl's loader searches /usr/local/lib at run time, so nothing here or in the
# runtime stage runs ldconfig.
# hadolint ignore=DL3003
RUN set -eux; \
    mkdir -p /tmp/cares /tmp/curl; \
    tar -xzf /tmp/cares.tar.gz --strip-components=1 -C /tmp/cares; \
    tar -xzf /tmp/curl.tar.gz --strip-components=1 -C /tmp/curl; \
    cd /tmp/cares; \
    ./configure --prefix=/usr/local --disable-static CFLAGS="-O2 -pipe"; \
    make -j"$(nproc)"; \
    make install; \
    cd /tmp/curl; \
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

# MI_NO_OPT_ARCH keeps mimalloc's armv8.1-a target out of an armv8-a image.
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

# No -march, so the same flags build amd64 and arm64. TORRENT_LDFLAGS is where
# another allocator object would join the link.
WORKDIR /tmp/libtorrent
RUN set -eux; \
    PKG_CONFIG_PATH=/usr/local/lib/pkgconfig ./configure --prefix=/usr/local \
        CFLAGS="-O2 -flto -pipe" CXXFLAGS="-O2 -flto -pipe"; \
    make -j"$(nproc)"; \
    make install

# The headless build: the display is a stub, and the rc sets daemon mode so the
# process stays in the foreground.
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

FROM ${ALPINE_IMAGE}

ARG APP_VERSION
ARG RTORRENT_VERSION=0.16.30

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-2.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="rTorrent ${RTORRENT_VERSION}"

ENV HOME=/config

# tini is PID 1. PHP is the CLI the rTorrent-side ruTorrent plugins run from the
# tree the pod mounts at /srv/rutorrent; this image carries no tree itself.
# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache \
        tini ca-certificates tzdata \
        php84 php84-mbstring php84-posix \
        libstdc++ openssl zlib nghttp2-libs brotli-libs zstd-libs libpsl libidn2

COPY --from=build /usr/local/bin/rtorrent /usr/local/bin/rtorrent
COPY --from=build /usr/local/lib/libtorrent.so* /usr/local/lib/
COPY --from=build /usr/local/lib/libcurl.so.4* /usr/local/lib/
COPY --from=build /usr/local/lib/libcares.so.2* /usr/local/lib/

# Alpine's PHP binary carries the version in its name, and the plugin scripts
# name `php`; the shared tree's configuration points at this path.
RUN ln -s /usr/bin/php84 /usr/local/bin/php

COPY conf/rtorrent.rc.example /app/rtorrent.rc.example
COPY --chmod=0755 conf/with-umask /usr/local/bin/with-umask

RUN set -eux; \
    test -n "${APP_VERSION}"; \
    install -d -o 65534 -g 65534 -m 0755 /config /run/rtorrent

USER 65534:65534
WORKDIR /config
VOLUME /config
EXPOSE 51413/tcp 51413/udp

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/with-umask", "/usr/local/bin/rtorrent"]
CMD ["-n", "-o", "import=/app/rtorrent.rc.example"]
