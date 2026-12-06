# syntax=docker/dockerfile:1.7
#
# Deluge, headless: the daemon and the web UI from one image.
#
# Built from the Deluge sdist on PyPI, pinned by version and by the sha256 of
# the source archive. The libtorrent Python bindings are built here from
# libtorrent's own release, pinned by version and sha256: no wheel carries the
# 1.2 line for this interpreter, and the 2.1 line is built with the ABI the
# release expects (README). There is no GTK client and none of its
# dependencies: the image holds `deluged` and `deluge-web` only, and a pod that
# wants both runs the same image twice with a different command.
#
# The version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).
# The runtime carries Python, the compiled extension module and its shared
# libraries, no build toolchain and no shell entrypoint: tini is PID 1 and
# starts one of the two entry points directly.

ARG PYTHON_IMAGE=docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

###############################################################################
# build
###############################################################################
FROM ${PYTHON_IMAGE} AS build

ARG APP_VERSION

# The libtorrent line, as the exact release tag's version. The tag is
# `v<version>` on arvidn/libtorrent and the tarball is the release asset. The
# matrix builds two images from this Dockerfile: 2.1.3 is the default (Deluge's
# own CI runs the 2.1 line, and 2.1 changed wait_for_alert to return bool,
# which is what keeps Deluge 2.2.0's alert thread from the 1.2-only crash), and
# 1.2.20 is offered for parity with the qBittorrent image's default variant.
# apps/qbittorrent/patches/libtorrent/<version>/ is where a compiled-defaults
# patch would be applied if this image ever gained a profile axis; this build
# applies none.
ARG LIBTORRENT_VERSION=2.1.3
ARG LIBTORRENT_SHA256=de05681acc564651211b4351af7d633a7a225587f0604611d657729dec299ae6

# Boost is the libtorrent bindings' only build dependency that Python does not
# bring: Boost.Python is linked by the extension module. Debian bookworm ships
# 1.74, whose Boost.Python does not compile against Python 3.12, so it is built
# from source here. The version and the tarball's name move together; the
# checksum is a person's half of a Renovate bump (see .github/renovate.json).
ARG BOOST_VERSION=1.86.0
ARG BOOST_TARBALL=boost_1_86_0
ARG BOOST_SHA256=2575e74ffc3ef1cd0babac2c1ee8bdb5782a0ee672b1912da40e5b4b591ca01f

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Deluge ${APP_VERSION}"

# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential binutils ca-certificates cmake ninja-build \
        libssl-dev pkg-config zlib1g-dev; \
    rm -rf /var/lib/apt/lists/*

ADD --checksum=sha256:${BOOST_SHA256} \
    https://archives.boost.io/release/${BOOST_VERSION}/source/${BOOST_TARBALL}.tar.gz \
    /tmp/boost.tar.gz

# Only Boost.Python is built and installed. The ABI tag in the library name is
# the interpreter's (`python312`), which is what the libtorrent build asks for.
# hadolint ignore=DL3003
RUN set -eux; \
    tar xzf /tmp/boost.tar.gz -C /tmp; \
    cd "/tmp/${BOOST_TARBALL}"; \
    ./bootstrap.sh --prefix=/opt/boost --with-python=/usr/local/bin/python3.12; \
    ./b2 -j"$(nproc)" --with-python variant=release link=shared runtime-link=shared \
        cxxstd=17 install; \
    cd /; rm -rf /tmp/boost.tar.gz "/tmp/${BOOST_TARBALL}"

ADD --checksum=sha256:${LIBTORRENT_SHA256} \
    https://github.com/arvidn/libtorrent/releases/download/v${LIBTORRENT_VERSION}/libtorrent-rasterbar-${LIBTORRENT_VERSION}.tar.gz \
    /tmp/libtorrent.tar.gz

# CMake rather than b2: it builds the static C++ core into the extension module
# and installs that module where this interpreter imports it, so the runtime
# needs no libtorrent-rasterbar.so of its own. Debian's CMake is older than the
# Boost release, so it is told not to look for Boost's own CMake package and
# to read the installation from BOOST_ROOT instead.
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
        -Dbuild_tests=OFF -Dbuild_examples=OFF -Dbuild_tools=OFF; \
    cmake --build /tmp/libtorrent-build -j"$(nproc)"; \
    cmake --install /tmp/libtorrent-build; \
    rm -rf /tmp/libtorrent.tar.gz /tmp/libtorrent-src /tmp/libtorrent-build

# The proof that the extension is the pinned line, and not something the base
# image happened to carry, comes before anything is copied out of this stage.
RUN LD_LIBRARY_PATH=/opt/boost/lib python -c "import libtorrent, sys; \
v = libtorrent.__version__; \
print('libtorrent', v); \
sys.exit(0 if v.split('.')[:3] == '${LIBTORRENT_VERSION}'.split('.') else 'libtorrent ' + v + ', expected ${LIBTORRENT_VERSION}')"

RUN set -eux; \
    strip --strip-unneeded /usr/local/lib/python3.12/site-packages/libtorrent*.so; \
    strip --strip-unneeded /opt/boost/lib/libboost_python312.so.*

###############################################################################
# runtime
###############################################################################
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

# tini is PID 1. Package versions are not pinned: the base image's Debian
# release branch supplies them at build time and the pushed digest records the
# set a build got.
# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends tini; \
    rm -rf /var/lib/apt/lists/*

ADD --checksum=sha256:${DELUGE_SHA256} \
    https://pypi.org/packages/source/d/deluge/deluge-${APP_VERSION}.tar.gz \
    /tmp/deluge.tar.gz

# The sdist is the pinned release; its dependencies resolve from PyPI at build
# time within the ranges it declares, and the image's digest records them. The
# GTK client is not installed, only the headless entry points.
#
# setuptools is bounded below the release that removed pkg_resources: Deluge
# 2.2.0's plugin manager imports it at startup (deluge/pluginmanagerbase.py:16),
# so 82.0.0's removal makes both entry points exit on import. pyOpenSSL is
# bounded below the release that removed CSR support: the daemon generates its
# RPC TLS certificate with OpenSSL.crypto.X509Req (deluge/crypto_utils.py:112),
# which 26.3.0 dropped.
RUN set -eux; \
    pip install --no-cache-dir "setuptools<82" "pyopenssl<26.3"; \
    pip install --no-cache-dir /tmp/deluge.tar.gz; \
    rm -f /tmp/deluge.tar.gz

RUN python -c "import importlib.metadata as m, sys; \
v = m.version('deluge'); \
sys.exit(0 if v == '${APP_VERSION}' else 'installed deluge ' + v + ', expected ${APP_VERSION}')"

# The extension module and the one shared library it links beyond the base
# image's own (libssl, libcrypto, libz and libpython are all in it). ldconfig
# records the library in the image's cache, which a read-only root filesystem
# still reads.
COPY --from=build /usr/local/lib/python3.12/site-packages/libtorrent*.so \
    /usr/local/lib/python3.12/site-packages/
COPY --from=build /opt/boost/lib/libboost_python312.so* /usr/local/lib/
RUN set -eux; \
    ldconfig; \
    python -c "import libtorrent; print('libtorrent', libtorrent.__version__)"

# HOME and the egg cache keep a stray write out of the read-only root
# filesystem: Deluge's config, plugins, state and generated torrents all live
# under -c /config, and anything a dependency caches goes to /tmp.
ENV HOME=/config \
    PYTHON_EGG_CACHE=/tmp/python-eggs \
    DELUGE_CONFIG=/config

RUN install -d -o 65534 -g 65534 -m 0755 /config

USER 65534:65534
WORKDIR /config
VOLUME /config
# 8112 is the web UI, 58846 the daemon's RPC. A pod runs this image twice: the
# daemon's RPC is pod-internal, the web UI is what the Gateway serves.
EXPOSE 8112 58846

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/deluged", "-d", "-c", "/config"]
