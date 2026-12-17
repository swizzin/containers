# syntax=docker/dockerfile:1.29
#
# Calibre-Web from the pinned PyPI release; docs/design.md has the runtime contract
# and the design notes, docs/building.md the pins.

ARG PYTHON_IMAGE=docker.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

FROM ${PYTHON_IMAGE}

ARG APP_VERSION
# The upstream release, from PyPI's stable /packages/source/ alias. A bump is
# both values together: the URL names APP_VERSION, the checksum is the file's.
ARG CALIBREWEB_SHA256=b94ba3d12cd92fb40bf3d6c6c54793ffeb4e1cc7f46a81a465fb4adfafa875db

# Calibre's empty-library schema, from the pinned Calibre tag; the app cannot
# create a library itself.
ARG CALIBRE_TAG=v9.20.0
ARG CALIBRE_SHA256=3503d771a142fcfb2c4461b4346ee0b53b95b117209240d40f264c1c1218225f

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="Calibre-Web ${APP_VERSION}"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# python-magic binds libmagic and Wand binds ImageMagick; tini is PID 1. Package
# versions come from the base image's Debian branch at build time.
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

# The sdist's dependencies resolve from PyPI within the ranges it declares.
RUN set -eux; \
    pip install --no-cache-dir /tmp/calibreweb.tar.gz; \
    rm -f /tmp/calibreweb.tar.gz

RUN python -c "import importlib.metadata as m, sys; \
v = m.version('calibreweb'); \
sys.exit(0 if v == '${APP_VERSION}' else 'installed calibreweb ' + v + ', expected ${APP_VERSION}')"

ADD --checksum=sha256:${CALIBRE_SHA256} \
    https://raw.githubusercontent.com/kovidgoyal/calibre/${CALIBRE_TAG}/resources/metadata_sqlite.sql \
    /tmp/metadata_sqlite.sql

# A Calibre database with Calibre's schema and a generated library id; the
# script's own pragmas set the schema version and application id.
RUN set -eux; \
    install -d -m 0755 /usr/share/calibre-web/empty-library; \
    python -c "import sqlite3, pathlib, uuid; \
db = sqlite3.connect('/usr/share/calibre-web/empty-library/metadata.db'); \
db.executescript(pathlib.Path('/tmp/metadata_sqlite.sql').read_text()); \
db.execute('INSERT INTO library_id (uuid) VALUES (?)', (str(uuid.uuid4()),)); \
db.commit(); \
db.close()"; \
    rm -f /tmp/metadata_sqlite.sql

COPY --chmod=0755 conf/with-umask /usr/local/bin/with-umask

RUN install -d -o 65534 -g 65534 -m 0755 /config

# CALIBRE_DBPATH holds app.db and gdrive.db, CACHE_DIRECTORY the thumbnail cache
# (by default inside the read-only site-packages); HOME keeps the rest out of
# the root filesystem.
ENV HOME=/config \
    CALIBRE_DBPATH=/config \
    CACHE_DIRECTORY=/config/cache \
    CALIBRE_PORT=8083

USER 65534:65534
WORKDIR /config
VOLUME /config
EXPOSE 8083

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/with-umask", "/usr/local/bin/cps"]
