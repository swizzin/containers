# syntax=docker/dockerfile:1.7
#
# jfa-go, the page that invites people onto a Jellyfin server.
#
# Built from the upstream release tarball with upstream's own Makefile: the Go
# binary plus the TypeScript/esbuild and Tailwind frontend, built into the
# binary as the Makefile's default `internal` assets, so the runtime holds one
# file and no data directory. Two switches differ from upstream's container, and
# both are this deployment's: the `external` asset build exists for that
# container's patch to setup.html, and `e2ee` needs libolm and cgo for a Matrix
# client this image does not run.
#
# The version is not defaulted: the generic workflows read it from
# metadata.yaml and pass APP_VERSION, so a hand build passes it too (README).

ARG GO_IMAGE=docker.io/library/golang:1.24-bookworm@sha256:1a6d4452c65dea36aac2e2d606b01b4a029ec90cc1ae53890540ce6173ea77ac
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian12:nonroot@sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab

FROM ${GO_IMAGE} AS build

ARG APP_VERSION
# The upstream release tarball. A bump is both values together: the URL names
# APP_VERSION, the checksum is the file's, and the ADD refuses a mismatch.
ARG JFA_SHA256=2bed1de149ee377df25775460a86619b58fc00d260b5ed518c8031af24213826

RUN test -n "${APP_VERSION}"

# Debian's Node runs the frontend steps (esbuild, Tailwind, mjml and the
# scripts under scripts/); make and the Go toolchain are already in the image.
# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends nodejs npm; \
    rm -rf /var/lib/apt/lists/*

ADD --checksum=sha256:${JFA_SHA256} \
    https://github.com/hrfee/jfa-go/archive/refs/tags/v${APP_VERSION}.tar.gz \
    /tmp/jfa-go.tar.gz

RUN set -eux; \
    mkdir -p /src; \
    tar -xzf /tmp/jfa-go.tar.gz --strip-components=1 -C /src; \
    rm -f /tmp/jfa-go.tar.gz

WORKDIR /src

# The lockfile pins the frontend toolchain; npm resolves its packages at build
# time within it, and the image's digest records the set a build got.
RUN npm ci --no-audit --no-fund

# VERSION is what the Makefile would otherwise take from git, and a tarball has
# no .git. E2EE=off keeps the build pure Go, so CGO_ENABLED=0 yields the static
# binary the runtime base expects. UPDATER=docker is what upstream's container
# is built with: an update check reports a new image instead of replacing this
# binary.
RUN set -eux; \
    CGO_ENABLED=0 make all VERSION="${APP_VERSION}" UPDATER=docker E2EE=off; \
    test -x build/jfa-go; \
    build/jfa-go -h > /tmp/version.txt 2>&1; \
    grep -qF "jfa-go version: ${APP_VERSION}" /tmp/version.txt; \
    install -d -m 0755 /empty/config

FROM ${RUNTIME_IMAGE}

ARG APP_VERSION

LABEL org.opencontainers.image.source="https://github.com/swizzin/containers" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.description="jfa-go ${APP_VERSION}"

COPY --from=build /src/build/jfa-go /opt/jfa-go/jfa-go

# A fresh volume mounted here takes the image directory's owner, which is the
# user a deployment runs; the app creates config.ini and everything else itself.
COPY --from=build --chown=65534:65534 /empty/config /config

# HOME and XDG_CONFIG_HOME keep state in /config; XDG_CACHE_HOME is /tmp
# because the swagger docs package jfa-go links creates its goimports cache at
# startup (golang.org/x/tools/internal/modindex/index.go:102-117 at v0.39.0).
# WORKDIR is the data path because loadHTML stats a template name in the working
# directory and reads a permission error as "a custom template"; the distroless
# image's /home/nonroot does that to any uid but its own.
ENV HOME=/config \
    XDG_CONFIG_HOME=/config \
    XDG_CACHE_HOME=/tmp \
    TMPDIR=/tmp

WORKDIR /config

USER 65534:65534
EXPOSE 8056
VOLUME /config

ENTRYPOINT ["/opt/jfa-go/jfa-go"]
CMD ["-data", "/config"]
