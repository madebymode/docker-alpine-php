# syntax=docker/dockerfile:1
#
# Hardened PHP-FPM image for PHP 8.4.
#
# Builder stage:        dhi.io/php:8.4-dev — DHI's own dev variant, which ships
#                       the PHP source in $PHP_SRC_DIR and a full phpize/compiler
#                       environment. Compiling against DHI's exact headers avoids
#                       the ABI mismatch caused by the official php:fpm-alpine
#                       image (different PCRE2 linking, different compile flags).
# Go builder stage:     compiles a static FastCGI health probe with no runtime
#                       dependencies.
# Runtime stage:        dhi.io/php:8.4-fpm — CIS-hardened, non-root,
#                       read-only rootfs with no shell.
#
# FPM handles public web traffic, so this image intentionally omits:
#   - pcntl     (fork/exec primitive, useful for post-exploitation RCE)
#   - PHP CLI   (replaced by a purpose-built static Go binary for healthchecks)
#   - Composer  (build tool, no place in a production runtime)

ARG PHP_VERSION_MAJOR=8.4
# DHI ships PHP security fixes on alpine3.22 first; see docs/builds.md (catalog#801).
ARG ALPINE_VERSION
ARG BUILDER_BASE_IMAGE=dhi.io/php:${PHP_VERSION_MAJOR}-alpine${ALPINE_VERSION}-dev
ARG BUILDER_BASE_REF=${BUILDER_BASE_IMAGE}
ARG BUILDER_BASE_DIGEST
ARG RUNTIME_BASE_IMAGE=dhi.io/php:${PHP_VERSION_MAJOR}-alpine${ALPINE_VERSION}-fpm
ARG RUNTIME_BASE_REF=${RUNTIME_BASE_IMAGE}
ARG RUNTIME_BASE_DIGEST

FROM ${RUNTIME_BASE_REF} AS runtime-base

# ---------------------------------------------------------------------------
# Builder — DHI dev variant
# ---------------------------------------------------------------------------
FROM ${BUILDER_BASE_REF} AS builder

RUN apk add --no-cache \
    bzip2-dev \
    freetype-dev \
    icu-dev \
    libjpeg-turbo-dev \
    libpng-dev \
    libwebp-dev \
    libxml2-dev \
    libzip-dev \
    mariadb-dev \
    oniguruma-dev \
    pax-utils \
    pcre2-dev \
    shared-mime-info

RUN cd $PHP_SRC_DIR/ext/gd && \
    phpize && \
    ./configure --with-jpeg --with-freetype --with-webp && \
    make -j"$(nproc)" install

RUN set -e; \
    for ext in bcmath bz2 exif mysqli pdo_mysql zip; do \
        cd $PHP_SRC_DIR/ext/$ext && \
        phpize && ./configure && make -j"$(nproc)" install; \
    done

RUN extension_root="$(dirname "$(php-config --extension-dir)")" && \
    mkdir -p "/opt/dhi-extensions$extension_root" && \
    cp -a "$extension_root/." "/opt/dhi-extensions$extension_root/"

# Keep libraries already shipped by the pinned DHI runtime base.
RUN --mount=type=bind,from=runtime-base,target=/mnt/dhi-runtime \
    mkdir -p /opt/runtime-libs && \
    find /opt/dhi-extensions -name '*.so' \
        -exec scanelf --needed --nobanner --format '%n\n' '{}' ';' | \
    tr ',' '\n' | grep -v '^$' | sort -u > /tmp/dep-names.txt; \
    while read -r lib; do \
        find /lib /usr/lib -name "$lib" -print -quit 2>/dev/null; \
    done < /tmp/dep-names.txt | sort -u > /tmp/dep-paths.txt; \
    while read -r f; do \
        scanelf --needed --nobanner --format '%n\n' "$f" 2>/dev/null | tr ',' '\n'; \
    done < /tmp/dep-paths.txt | grep -v '^$' | sort -u | while read -r lib; do \
        find /lib /usr/lib -name "$lib" -print -quit 2>/dev/null; \
    done >> /tmp/dep-paths.txt; \
    sort -u /tmp/dep-paths.txt | while read -r f; do \
        [ -n "$f" ] || continue; \
        lib="${f##*/}"; \
        if [ -e "/mnt/dhi-runtime/lib/$lib" ] || [ -L "/mnt/dhi-runtime/lib/$lib" ] || \
           [ -e "/mnt/dhi-runtime/usr/lib/$lib" ] || [ -L "/mnt/dhi-runtime/usr/lib/$lib" ]; then \
            continue; \
        fi; \
        cp -L --parents "$f" /opt/runtime-libs || exit 1; \
    done

RUN mkdir -p /opt/dhi-conf && \
    printf '%s\n' \
        'extension=bcmath.so' \
        'extension=bz2.so' \
        'extension=exif.so' \
        'extension=gd.so' \
        'extension=mysqli.so' \
        'extension=pdo_mysql.so' \
        'extension=zip.so' \
        > /opt/dhi-conf/zz-extensions.ini && \
    printf '%s\n' \
        '[www]' \
        'pm.status_path = /status' \
        'pm = dynamic' \
        'pm.max_children = 20' \
        'pm.start_servers = 4' \
        'pm.min_spare_servers = 2' \
        'pm.max_spare_servers = 6' \
        'pm.max_requests = 500' \
        > /opt/dhi-conf/zz-fpm-pool.conf

# ---------------------------------------------------------------------------
# Go builder
# ---------------------------------------------------------------------------
FROM golang:1.27-alpine3.25 AS go-builder

COPY _shared/go.mod _shared/fcgi-health.go /src/
RUN cd /src && \
    CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -o /fcgi-health .

# ---------------------------------------------------------------------------
# Hardened runtime
# ---------------------------------------------------------------------------
FROM runtime-base

ARG RUNTIME_BASE_IMAGE
ARG RUNTIME_BASE_DIGEST
ARG PHP_VERSION_MAJOR

LABEL org.opencontainers.image.base.name="${RUNTIME_BASE_IMAGE}" \
      org.opencontainers.image.base.digest="${RUNTIME_BASE_DIGEST}"

COPY --from=builder /opt/dhi-extensions/ /
COPY --from=builder /opt/runtime-libs/ /
COPY --from=builder /usr/share/mime /usr/share/mime
COPY --from=builder /opt/dhi-conf/zz-extensions.ini  /opt/php-${PHP_VERSION_MAJOR}/etc/php/conf.d/zz-extensions.ini
COPY _shared/zz-performance.ini /opt/php-${PHP_VERSION_MAJOR}/etc/php/conf.d/zz-performance.ini
COPY --from=builder /opt/dhi-conf/zz-fpm-pool.conf   /opt/php-${PHP_VERSION_MAJOR}/etc/php-fpm.d/zz-fpm-pool.conf

COPY --from=go-builder /fcgi-health /usr/local/bin/fcgi-health

ENV HOME="/tmp" \
    XDG_CACHE_HOME="/tmp/.cache" \
    PATH="/app/vendor/bin:${PATH}" \
    PHP_INI_SCAN_DIR="/opt/php-${PHP_VERSION_MAJOR}/etc/php/conf.d:/opt/mode/conf.d"

WORKDIR /app
EXPOSE 9000

HEALTHCHECK --interval=5s --timeout=2s --start-period=5s \
  CMD ["/usr/local/bin/fcgi-health"]

CMD ["-F"]
