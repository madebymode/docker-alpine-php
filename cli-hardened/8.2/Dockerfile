# syntax=docker/dockerfile:1
ARG PHP_VERSION_MAJOR=8.2
# DHI ships PHP security fixes on alpine3.22 first; see docs/builds.md (catalog#801).
ARG ALPINE_VERSION=3.22
ARG BUILDER_BASE_IMAGE=dhi.io/php:${PHP_VERSION_MAJOR}-alpine${ALPINE_VERSION}-dev
ARG BUILDER_BASE_REF=${BUILDER_BASE_IMAGE}
ARG RUNTIME_BASE_IMAGE=dhi.io/php:${PHP_VERSION_MAJOR}-alpine${ALPINE_VERSION}
ARG RUNTIME_BASE_REF=${RUNTIME_BASE_IMAGE}

FROM ${RUNTIME_BASE_REF} AS runtime-base
FROM ${BUILDER_BASE_REF} AS builder

ARG PHP_VERSION_MAJOR
COPY _shared/build-extensions.sh /tmp/build-extensions.sh
RUN sh /tmp/build-extensions.sh

COPY _shared/stage-runtime.sh /tmp/stage-runtime.sh
RUN --mount=type=bind,from=runtime-base,target=/mnt/runtime \
    sh /tmp/stage-runtime.sh

FROM runtime-base
ARG PHP_VERSION_MAJOR
ARG RUNTIME_BASE_IMAGE
ARG RUNTIME_BASE_DIGEST

LABEL org.opencontainers.image.base.name="${RUNTIME_BASE_IMAGE}" \
      org.opencontainers.image.base.digest="${RUNTIME_BASE_DIGEST}"

COPY --from=builder /opt/cli-runtime/ /

ENV HOME=/tmp \
    XDG_CACHE_HOME=/tmp/.cache \
    PHP_INI_SCAN_DIR=/opt/php-${PHP_VERSION_MAJOR}/etc/php/conf.d:/opt/mode/conf.d

WORKDIR /app
USER 65532:65532

# Check extension loading and CLI behavior on each target architecture.
RUN --mount=type=bind,source=_shared/check-runtime.php,target=/check-runtime.php \
    ["php", "/check-runtime.php"]

ENTRYPOINT ["php"]
CMD ["-v"]
