# syntax=docker/dockerfile:1.7
#
# Calibre-Web, the web front end for a Calibre library.
#
# Built from the upstream release on PyPI, pinned by version and by the
# sha256 of the source archive. This is the slim variant: Calibre's
# ebook-convert is not installed, so format conversion is unavailable. A
# `-full` variant would add Calibre here and nothing else in the runtime stage
# has to change for it.
#
# The version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).
# The runtime carries Python and the two libraries the app binds through
# ctypes (libmagic, ImageMagick), no build toolchain and no shell entrypoint:
# tini is PID 1 and starts `cps` directly.

ARG PYTHON_IMAGE=docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

FROM ${PYTHON_IMAGE}

ARG APP_VERSION
# The upstream release, from PyPI's stable /packages/source/ alias. A bump is
# both values together: the URL names APP_VERSION, the checksum is the file's.
ARG CALIBREWEB_SHA256=6978e6143aedddf59d6709a060d1320159c17b7c986bec1878a6bd75f252f629

# Calibre's own empty-library schema. The app cannot create a library, so the
# image ships what `metadata_sqlite.sql` describes, from the pinned Calibre tag
# (a Calibre-created library is the supported way to add books to one).
ARG CALIBRE_TAG=v9.20.0
ARG CALIBRE_SHA256=3503d771a142fcfb2c4461b4346ee0b53b95b117209240d40f264c1c1218225f

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Calibre-Web ${APP_VERSION}"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# python-magic binds libmagic; Wand binds ImageMagick's wand library (both are
# imported behind try/except, but cover conversion and file-type detection need
# them). tini is PID 1. Package versions are not pinned: the base image's
# Debian release branch supplies them at build time and the pushed digest
# records the set a build got.
# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        libmagic1 libmagickwand-6.q16-6 tini; \
    rm -rf /var/lib/apt/lists/*

RUN test -n "${APP_VERSION}"

ADD --checksum=sha256:${CALIBREWEB_SHA256} \
    https://pypi.org/packages/source/c/calibreweb/calibreweb-${APP_VERSION}.tar.gz \
    /tmp/calibreweb.tar.gz

# The sdist is the pinned release; its dependencies resolve from PyPI at build
# time within the ranges it declares, and the image's digest records them.
RUN set -eux; \
    pip install --no-cache-dir /tmp/calibreweb.tar.gz; \
    rm -f /tmp/calibreweb.tar.gz

RUN python -c "import importlib.metadata as m, sys; \
v = m.version('calibreweb'); \
sys.exit(0 if v == '${APP_VERSION}' else 'installed calibreweb ' + v + ', expected ${APP_VERSION}')"

ADD --checksum=sha256:${CALIBRE_SHA256} \
    https://raw.githubusercontent.com/kovidgoyal/calibre/${CALIBRE_TAG}/resources/metadata_sqlite.sql \
    /tmp/metadata_sqlite.sql

# The empty library is a Calibre database with Calibre's schema and library id;
# the script's own pragmas set the schema version and application id.
RUN set -eux; \
    install -d -m 0755 /usr/share/calibre-web/empty-library; \
    python -c "import sqlite3, pathlib, uuid; \
db = sqlite3.connect('/usr/share/calibre-web/empty-library/metadata.db'); \
db.executescript(pathlib.Path('/tmp/metadata_sqlite.sql').read_text()); \
db.execute('INSERT INTO library_id (uuid) VALUES (?)', (str(uuid.uuid4()),)); \
db.commit(); \
db.close()"; \
    rm -f /tmp/metadata_sqlite.sql

RUN install -d -o 65534 -g 65534 -m 0755 /config

# The app reads CALIBRE_DBPATH for app.db and gdrive.db, and CACHE_DIRECTORY for
# its thumbnail/cache tree, which would otherwise default inside the
# read-only site-packages. HOME keeps anything else out of the root filesystem.
ENV HOME=/config \
    CALIBRE_DBPATH=/config \
    CACHE_DIRECTORY=/config/cache \
    CALIBRE_PORT=8083

USER 65534:65534
WORKDIR /config
VOLUME /config
EXPOSE 8083

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/cps"]
