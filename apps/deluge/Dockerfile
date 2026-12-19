# syntax=docker/dockerfile:1.29
#
# Deluge 2.2.0 headless, one image per libtorrent line; docs/design.md has
# the runtime contract and the design notes, docs/building.md the pins.

ARG PYTHON_IMAGE=docker.io/library/python:3.12-alpine@sha256:bc21b0346f531d55bcf3759f1f03df668fa0f0ba6bb1f5fa50f395f9dd680ea7

# RARLAB's UnRAR for Deluge's Extractor plugin, which runs `unrar` from PATH.
# Every image here uses the same digest; the Renovate rule bumps them together.
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.3.2-ls19@sha256:9f1d78bb7c2439ae5938f73c294b17dbc2b9f61b8260eae91bd0a004c1de2198

###############################################################################
# build
###############################################################################
FROM ${PYTHON_IMAGE} AS build

# The libtorrent line, as the exact release tag (`v<version>`). 2.1.3 is the
# default because Deluge's own CI runs 2.1; 1.2.20 is parity with qBittorrent's
# default variant. The version and its patch directory travel together.
ARG LIBTORRENT_VERSION=2.1.3
ARG LIBTORRENT_SHA256=de05681acc564651211b4351af7d633a7a225587f0604611d657729dec299ae6

# Boost.Python is the extension's only build dependency Python does not bring.
# It is built statically with -fPIC; Debian's and Alpine's packaged Boost are
# too old for Python 3.12. The tarball is the b2-nodocs asset of boostorg/boost's
# release, named by the version as Renovate writes it.
ARG BOOST_VERSION=1.92.0
ARG BOOST_SHA256=e2a814b3a158ab482c7a3d330f8bf5a7a8423d258a4e2fb396996e00fcee2111

# mimalloc, preloaded into the Python process (docs/design.md "Why mimalloc"). The same
# release qBittorrent pins; a Renovate rule groups them.
ARG MIMALLOC_TAG=v3.7.2
ARG MIMALLOC_SHA256=17dc88504eeb6afd06608fb3ee9ded73e1b482a8a606fbccf195a0fd3200b7eb

# hadolint ignore=DL3018
RUN apk add --no-cache \
        build-base binutils cmake ninja linux-headers openssl-dev zlib-dev

ADD --checksum=sha256:${BOOST_SHA256} \
    https://github.com/boostorg/boost/releases/download/boost-${BOOST_VERSION}/boost-${BOOST_VERSION}-b2-nodocs.tar.gz \
    /tmp/boost.tar.gz

# Only Boost.Python is built, as a static -fPIC library; the ABI tag in its
# name is the interpreter's.
# hadolint ignore=DL3003
RUN set -eux; \
    tar xzf /tmp/boost.tar.gz -C /tmp; \
    cd "/tmp/boost-${BOOST_VERSION}"; \
    ./bootstrap.sh --prefix=/opt/boost --with-python=/usr/local/bin/python3.12; \
    ./b2 -j"$(nproc)" --with-python variant=release link=static \
        runtime-link=shared cxxstd=17 cxxflags=-fPIC install; \
    cd /; rm -rf /tmp/boost.tar.gz "/tmp/boost-${BOOST_VERSION}"; \
    test -f /opt/boost/lib/libboost_python312.a; \
    test ! -e /opt/boost/lib/libboost_python312.so

ADD --checksum=sha256:${LIBTORRENT_SHA256} \
    https://github.com/arvidn/libtorrent/releases/download/v${LIBTORRENT_VERSION}/libtorrent-rasterbar-${LIBTORRENT_VERSION}.tar.gz \
    /tmp/libtorrent.tar.gz

# CMake rather than b2: it builds the C++ core into the extension module. musl
# resolves symbols at load time, so libpython is linked last. The ABI-1 edit is
# because Deluge 2.2.0 sets settings ABI 2 does not register (docs/building.md "Pins to lift").
RUN set -eux; \
    mkdir -p /tmp/libtorrent-src; \
    tar xzf /tmp/libtorrent.tar.gz -C /tmp/libtorrent-src --strip-components=1; \
    sed -i 's/ENABLED TORRENT_ABI_VERSION=2/ENABLED TORRENT_ABI_VERSION=1/' \
        /tmp/libtorrent-src/CMakeLists.txt; \
    cmake -S /tmp/libtorrent-src -B /tmp/libtorrent-build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DBUILD_SHARED_LIBS=OFF \
        -DBOOST_ROOT=/opt/boost \
        -DBoost_NO_BOOST_CMAKE=ON \
        -Dboost-python-module-name=python312 \
        -Dpython-bindings=ON \
        -Dpython-install-system-dir=ON \
        -Dbuild_tests=OFF -Dbuild_examples=OFF -Dbuild_tools=OFF \
        -DCMAKE_CXX_STANDARD_LIBRARIES="-L/usr/local/lib -lpython3.12"; \
    cmake --build /tmp/libtorrent-build -j"$(nproc)"; \
    cmake --install /tmp/libtorrent-build; \
    rm -rf /tmp/libtorrent.tar.gz /tmp/libtorrent-src /tmp/libtorrent-build

ADD --checksum=sha256:${MIMALLOC_SHA256} \
    https://github.com/microsoft/mimalloc/archive/refs/tags/${MIMALLOC_TAG}.tar.gz \
    /tmp/mimalloc.tar.gz

# The options are qBittorrent's, as a shared library because this image
# preloads it. MI_LIBC_MUSL matches this base, MI_NO_OPT_ARCH keeps armv8.1-a
# off the arm64 baseline, and stats/profile are off; the build checks both.
RUN set -eux; \
    mkdir -p /tmp/mimalloc-src; \
    tar xzf /tmp/mimalloc.tar.gz -C /tmp/mimalloc-src --strip-components=1; \
    cmake -S /tmp/mimalloc-src -B /tmp/mimalloc-build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/opt/mimalloc \
        -DMI_OVERRIDE=ON \
        -DMI_BUILD_SHARED=ON \
        -DMI_BUILD_STATIC=OFF \
        -DMI_BUILD_OBJECT=OFF \
        -DMI_BUILD_TESTS=OFF \
        -DMI_SECURE=OFF \
        -DMI_DEBUG=OFF \
        -DMI_LIBC_MUSL=ON \
        -DMI_NO_OPT_ARCH=ON \
        -DMI_STATS=OFF \
        -DMI_PROFILE=OFF > /tmp/mimalloc-configure.log 2>&1; \
    cat /tmp/mimalloc-configure.log; \
    grep -qF 'Disable detailed statistics' /tmp/mimalloc-configure.log; \
    grep -qF 'Disable profiling' /tmp/mimalloc-configure.log; \
    cmake --build /tmp/mimalloc-build -j"$(nproc)"; \
    cmake --install /tmp/mimalloc-build; \
    rm -rf /tmp/mimalloc.tar.gz /tmp/mimalloc-src /tmp/mimalloc-build /tmp/mimalloc-configure.log; \
    test -e /opt/mimalloc/lib/libmimalloc.so

# Prove the extension is the pinned line, has no Boost shared library, and that
# mimalloc is live, before anything is copied out of this stage.
RUN set -eux; \
    LD_PRELOAD=/opt/mimalloc/lib/libmimalloc.so MIMALLOC_VERBOSE=1 \
        python -c "import libtorrent; print('libtorrent', libtorrent.__version__)" \
        >/tmp/probe.log 2>&1; \
    cat /tmp/probe.log; \
    grep -q "libtorrent ${LIBTORRENT_VERSION}" /tmp/probe.log; \
    grep -q 'mimalloc: process init' /tmp/probe.log; \
    readelf -d /usr/local/lib/python3.12/site-packages/libtorrent*.so > /tmp/needed.txt; \
    if grep -q 'libboost' /tmp/needed.txt; then \
        printf 'the extension still links a Boost shared library\n' >&2; exit 1; \
    fi

RUN set -eux; \
    strip --strip-unneeded /usr/local/lib/python3.12/site-packages/libtorrent*.so; \
    strip --strip-unneeded /opt/mimalloc/lib/libmimalloc.so.*

###############################################################################
# plugin
###############################################################################
# The SessionSettings core plugin, built as an egg: the form Deluge's plugin
# manager scans for in its plugins directory.
FROM ${PYTHON_IMAGE} AS plugin

RUN pip install --no-cache-dir "setuptools<82"

COPY plugin/ /src/
WORKDIR /src
RUN python setup.py -q bdist_egg

###############################################################################
# runtime
###############################################################################
FROM --platform=${TARGETPLATFORM} ${UNRAR_IMAGE} AS unrar

FROM ${PYTHON_IMAGE}

ARG APP_VERSION

# The Deluge release from PyPI's stable /packages/source/ alias. A bump is both
# values: the URL names APP_VERSION and the checksum is its file's.
ARG DELUGE_SHA256=f0fc64e052334ef294ca3951975dd926f129d62813f6c909bb523d914abe6537

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Deluge ${APP_VERSION}, headless daemon and web UI"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# tini is PID 1; libstdc++ is the extension's DT_NEEDED beyond the base image's
# libraries. apk resolves both from the pinned Alpine branch.
# hadolint ignore=DL3018
RUN apk add --no-cache tini libstdc++ tzdata

ADD --checksum=sha256:${DELUGE_SHA256} \
    https://pypi.org/packages/source/d/deluge/deluge-${APP_VERSION}.tar.gz \
    /tmp/deluge.tar.gz

COPY patches/web-auth-bypass.patch /tmp/web-auth-bypass.patch

# Two bounds Deluge 2.2.0 needs (docs/building.md "Pins to lift"): pkg_resources was
# removed in setuptools 82 and X509Req in pyOpenSSL 26.3. --no-compile keeps
# every .pyc out, so a pruned package leaves no bytecode.
# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache patch; \
    tar xzf /tmp/deluge.tar.gz -C /tmp; \
    patch -p1 -d "/tmp/deluge-${APP_VERSION}" < /tmp/web-auth-bypass.patch; \
    pip install --no-cache-dir --no-compile "setuptools<82" "pyopenssl<26.3"; \
    pip install --no-cache-dir --no-compile "/tmp/deluge-${APP_VERSION}"; \
    rm -rf /tmp/deluge.tar.gz "/tmp/deluge-${APP_VERSION}" /tmp/web-auth-bypass.patch; \
    apk del patch

RUN python -c "import importlib.metadata as m, sys; \
v = m.version('deluge'); \
sys.exit(0 if v == '${APP_VERSION}' else 'installed deluge ' + v + ', expected ${APP_VERSION}')"

# The extension module, mimalloc and UnRAR; the rest of the module's DT_NEEDED
# (libpython, libssl, libcrypto, libstdc++, musl) is the base image's.
COPY --from=build /usr/local/lib/python3.12/site-packages/libtorrent*.so \
    /usr/local/lib/python3.12/site-packages/
COPY --from=build /opt/mimalloc/lib/libmimalloc.so* /usr/local/lib/
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar
COPY --chmod=0755 conf/with-umask /usr/local/bin/with-umask
COPY --from=plugin /src/dist/*.egg \
    /usr/local/lib/python3.12/site-packages/deluge/plugins/

# The Python toolchain is not in the runtime: nothing installed needs pip or
# wheel, and setuptools stays only for pkg_resources. Tests and the GTK UI go.
RUN set -eux; \
    site=/usr/local/lib/python3.12/site-packages; \
    rm -rf "${site}/pip" "${site}/pip-"*.dist-info \
        "${site}/wheel" "${site}/wheel-"*.dist-info; \
    rm -f /usr/local/bin/pip /usr/local/bin/pip3 /usr/local/bin/pip3.12 \
        /usr/local/bin/wheel; \
    rm -rf "${site}/deluge/tests" "${site}/deluge/ui/gtk3" "${site}/deluge/ui/gtkui.py"; \
    rm -rf "${site}/twisted/test" "${site}/twisted/trial"

# mimalloc is the process allocator for both entry points, so preloading it
# needs no prefix in a command. Config, plugins, state and torrents are under
# -c /config; anything a dependency caches goes to /tmp.
ENV LD_PRELOAD=/usr/local/lib/libmimalloc.so \
    HOME=/config \
    PYTHON_EGG_CACHE=/tmp/python-eggs \
    DELUGE_CONFIG=/config

RUN set -eux; \
    mkdir -p /config; \
    chown 65534:65534 /config; \
    chmod 0755 /config

USER 65534:65534
WORKDIR /config
VOLUME /config
# 8112 is the web UI, 58846 the daemon's RPC. A pod runs this image twice; the
# web UI is what the Gateway serves, and the RPC stays pod-internal by default.
EXPOSE 8112 58846

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/with-umask"]
CMD ["/usr/local/bin/deluged", "-d", "-c", "/config"]
