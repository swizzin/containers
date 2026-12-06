# syntax=docker/dockerfile:1.7
#
# Deluge, headless: the daemon and the web UI from one image.
#
# Built from the Deluge sdist on PyPI, pinned by version and by the sha256 of
# the source archive, with one small patch (web-auth-bypass.patch). The
# libtorrent Python bindings are compiled from libtorrent's own release into a
# single self-contained extension module: Boost.Python and libtorrent's C++ core
# are linked statically, so the runtime carries no libboost_* and no
# libtorrent-rasterbar.so. mimalloc is preloaded into the Python process.
#
# There is no GTK client and none of its dependencies: the image holds
# `deluged` and `deluge-web` only, and a pod that wants both runs the same image
# twice with a different command. The two libtorrent lines (2.1.3 default,
# 1.2.20) are two builds of this one Dockerfile.
#
# The version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).
# PID 1 is tini and starts one of the two entry points directly.

ARG PYTHON_IMAGE=docker.io/library/python:3.12-alpine@sha256:c5ba3deef00c7758561a0f03c26f44f10589263d40e732b8748e0d1f38f6dd89

# RARLAB's UnRAR, for Deluge's Extractor plugin: it runs `unrar` from PATH for
# .rar (deluge/plugins/Extractor/deluge_extractor/core.py:61-70). The binary is
# the one every image here uses, from the same digest, so one unrar reaches all
# of them; the Renovate rule for that dep bumps them together.
ARG UNRAR_IMAGE=ghcr.io/linuxserver/unrar:7.2.7-ls18@sha256:48c0ce2609bb3c35764956bbd9395e95b177421e3c74b3628c3676029f24f2e0

###############################################################################
# build
###############################################################################
FROM ${PYTHON_IMAGE} AS build

# The libtorrent line, as the exact release tag's version. The tag is
# `v<version>` on arvidn/libtorrent and the tarball is the release asset. 2.1.3
# is the default: Deluge's own CI runs the 2.1 line, and 2.1 changed
# wait_for_alert to return bool, which is what keeps Deluge 2.2.0's alert thread
# from the 1.2-only crash. 1.2.20 is offered for parity with the qBittorrent
# image's default variant.
# apps/qbittorrent/patches/libtorrent/<version>/ is where a compiled-defaults
# patch would be applied if this image ever gained a profile axis; this build
# applies none.
ARG LIBTORRENT_VERSION=2.1.3
ARG LIBTORRENT_SHA256=de05681acc564651211b4351af7d633a7a225587f0604611d657729dec299ae6

# Boost is the libtorrent bindings' only build dependency that Python does not
# bring: Boost.Python is linked into the extension module. Debian's and Alpine's
# packaged Boost are too old for Python 3.12, so it is built from source,
# statically (link=static) and with -fPIC, and never reaches the runtime.
# The version and the tarball's name move together; the checksum is a person's
# half of a Renovate bump (see .github/renovate.json).
ARG BOOST_VERSION=1.86.0
ARG BOOST_TARBALL=boost_1_86_0
ARG BOOST_SHA256=2575e74ffc3ef1cd0babac2c1ee8bdb5782a0ee672b1912da40e5b4b591ca01f

# mimalloc, preloaded into the Python process (README "Why mimalloc"). This is
# the same release apps/qbittorrent has pinned; a Renovate rule groups them. The
# tag and the archive's sha256 are two ARGs because Renovate cannot compute the
# second.
ARG MIMALLOC_TAG=v3.7.1
ARG MIMALLOC_SHA256=8bc9f820eaf3dad3509d7930d80c40512bc51e04989641f892ee64c46b7ab0d8

# hadolint ignore=DL3018
RUN apk add --no-cache \
        build-base binutils cmake ninja linux-headers openssl-dev zlib-dev

ADD --checksum=sha256:${BOOST_SHA256} \
    https://archives.boost.io/release/${BOOST_VERSION}/source/${BOOST_TARBALL}.tar.gz \
    /tmp/boost.tar.gz

# Only Boost.Python is built and installed, as a static -fPIC library. The ABI
# tag in the name is the interpreter's (`python312`), which is what the
# libtorrent build asks for.
# hadolint ignore=DL3003
RUN set -eux; \
    tar xzf /tmp/boost.tar.gz -C /tmp; \
    cd "/tmp/${BOOST_TARBALL}"; \
    ./bootstrap.sh --prefix=/opt/boost --with-python=/usr/local/bin/python3.12; \
    ./b2 -j"$(nproc)" --with-python variant=release link=static \
        runtime-link=shared cxxstd=17 cxxflags=-fPIC install; \
    cd /; rm -rf /tmp/boost.tar.gz "/tmp/${BOOST_TARBALL}"; \
    test -f /opt/boost/lib/libboost_python312.a; \
    test ! -e /opt/boost/lib/libboost_python312.so

ADD --checksum=sha256:${LIBTORRENT_SHA256} \
    https://github.com/arvidn/libtorrent/releases/download/v${LIBTORRENT_VERSION}/libtorrent-rasterbar-${LIBTORRENT_VERSION}.tar.gz \
    /tmp/libtorrent.tar.gz

# CMake rather than b2: it builds the C++ core statically into the extension
# module and installs that module where this interpreter imports it. Alpine's
# musl loader resolves an extension's symbols at load time and will not fall
# back to the executable the way glibc does, so libpython is linked last
# (CMAKE_CXX_STANDARD_LIBRARIES) and becomes the module's DT_NEEDED entry.
#
# libtorrent's CMake maps `deprecated-functions` to ABI 2 while its b2 build and
# its published Python wheels map it to ABI 1 (CMakeLists.txt:745, Jamfile:703);
# Deluge 2.2.0 sets deprecated settings such as ignore_resume_timestamps and
# exits at startup unless their names are registered, so this build asks for
# the wheels' ABI.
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

# The options are apps/qbittorrent's, with a shared library instead of an object
# because this image preloads it. MI_LIBC_MUSL is what makes mimalloc's libc
# calls compatible with this base. MI_STATS and MI_PROFILE are off: nothing
# reads either. MI_NO_OPT_ARCH keeps mimalloc's own -march=armv8.1-a out of the
# arm64 build, which would fault on an ARMv8.0 core. The build fails unless
# mimalloc's configure output says the two are off.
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

# The proof that the extension is the pinned line, that it carries no Boost
# shared library, and that mimalloc is live in the process, before anything is
# copied out of this stage.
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
# The SessionSettings core plugin is built here as an egg, the form Deluge's
# plugin manager scans for in its plugins directory.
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

# The Deluge release, from PyPI's stable /packages/source/ alias. A bump is
# both values together: the URL names APP_VERSION, the checksum is the file's.
ARG DELUGE_SHA256=f0fc64e052334ef294ca3951975dd926f129d62813f6c909bb523d914abe6537

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Deluge ${APP_VERSION}, headless daemon and web UI"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# tini is PID 1. libstdc++ is the extension module's DT_NEEDED beyond the base
# image's own libraries; the stock python:alpine image does not carry it.
# Package versions are not pinned: the base image's Alpine release branch
# supplies them at build time and the pushed digest records the set a build got.
# hadolint ignore=DL3018
RUN apk add --no-cache tini libstdc++

ADD --checksum=sha256:${DELUGE_SHA256} \
    https://pypi.org/packages/source/d/deluge/deluge-${APP_VERSION}.tar.gz \
    /tmp/deluge.tar.gz

COPY patches/web-auth-bypass.patch /tmp/web-auth-bypass.patch

# The two bounds are Deluge 2.2.0's: pkg_resources (pluginmanagerbase.py:16,
# removed in setuptools 82; develop fixed it in 8fb098dca839) and X509Req
# (crypto_utils.py:112, removed in pyOpenSSL 26.3; develop fixed it in c31314dded6a).
# --no-compile keeps every .pyc out, so a pruned package leaves no bytecode.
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
# (libpython, libssl, libcrypto, libstdc++, musl) is the base image's own.
COPY --from=build /usr/local/lib/python3.12/site-packages/libtorrent*.so \
    /usr/local/lib/python3.12/site-packages/
COPY --from=build /opt/mimalloc/lib/libmimalloc.so* /usr/local/lib/
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar
COPY --from=plugin /src/dist/*.egg \
    /usr/local/lib/python3.12/site-packages/deluge/plugins/

# The Python toolchain is not part of the runtime: nothing installed here needs
# pip or wheel, and setuptools stays only for pkg_resources. Deluge's tests and
# GTK UI, and Twisted's test runner, are not reachable from either entry point.
RUN set -eux; \
    site=/usr/local/lib/python3.12/site-packages; \
    rm -rf "${site}/pip" "${site}/pip-"*.dist-info \
        "${site}/wheel" "${site}/wheel-"*.dist-info; \
    rm -f /usr/local/bin/pip /usr/local/bin/pip3 /usr/local/bin/pip3.12 \
        /usr/local/bin/wheel; \
    rm -rf "${site}/deluge/tests" "${site}/deluge/ui/gtk3" "${site}/deluge/ui/gtkui.py"; \
    rm -rf "${site}/twisted/test" "${site}/twisted/trial"

# mimalloc is the process allocator, not libtorrent's alone: Python's own
# objects and every libtorrent worker thread allocate through it. Preloading it
# also covers both entry points without an LD_PRELOAD prefix in the chart's
# command. HOME and the egg cache keep a stray write out of the read-only root;
# Deluge's config, plugins, state and generated torrents all live under
# -c /config, and anything a dependency caches goes to /tmp.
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
# 8112 is the web UI, 58846 the daemon's RPC. A pod runs this image twice: the
# daemon's RPC is pod-internal unless the chart opts into the thin client, and
# the web UI is what the Gateway serves.
EXPOSE 8112 58846

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/usr/local/bin/deluged", "-d", "-c", "/config"]
