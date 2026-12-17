# PHP 8.4 FPM Hardened

Three-stage build on top of the [CIS Docker Hardened Image](https://dhi.io) runtime:

| Stage | Base | Purpose |
|-------|------|---------|
| `builder` | `dhi.io/php:8.4-alpine3.24-dev` | Compiles extensions against DHI's exact PHP binary using `$PHP_SRC_DIR` |
| `go-builder` | `golang:1.27-alpine3.25` | Builds the static `fcgi-health` probe binary |
| runtime | `dhi.io/php:8.4-alpine3.24-fpm` | CIS-hardened, non-root, read-only rootfs |

The `-dev` variant is used as the builder because it shares the exact PHP ABI with the runtime — extensions compiled against the official `php:fpm-alpine` image are ABI-incompatible with DHI (different PCRE2 linking).

The resulting image tag is:

```
mxmd/php:fpm-hardened-8.4
```

For published vulnerability assessments, see
[how to download, view, and validate OpenVEX](../../docs/supply-chain.md#viewing-hardened-image-openvex).

## Prerequisites

```bash
docker login dhi.io
```

DHI is a paid registry. The dev and fpm base images are pulled at build time.

## Extension set

Compiled from `$PHP_SRC_DIR` in the builder stage:

| Extension | Source |
|-----------|--------|
| bcmath, bz2, exif, fileinfo, gd, mysqli, pdo_mysql, zip | Compiled from PHP source |
| intl, mbstring, opcache, sodium, sockets, xml, dom, curl, openssl | Bundled in DHI runtime |

The shared MIME database from Alpine's `shared-mime-info` package is copied into the runtime image at `/usr/share/mime` for MIME detection parity with the standard 8.x images.

`pcntl` is intentionally excluded — it exposes fork/exec primitives that are useful for post-exploitation in web-facing containers.

## Performance settings (baked in)

```ini
memory_limit=512M
opcache.enable=1
opcache.enable_cli=1
opcache.memory_consumption=256
opcache.interned_strings_buffer=32
opcache.max_accelerated_files=32531
opcache.force_restart_timeout=180
opcache.save_comments=1
opcache.enable_file_override=0
opcache.validate_timestamps=0
opcache.jit=disable
opcache.jit_buffer_size=0
opcache.preload=
opcache.preload_user=
realpath_cache_size=4096K
realpath_cache_ttl=600
expose_php=Off
```

These production defaults come from the shared [`zz-performance.ini`](../_shared/zz-performance.ini).
Replace/restart the FPM container after deployments because timestamp validation is disabled.
For development overrides, JIT/preload opt-in, and monitoring, see the
[hardened image performance guide](../PERFORMANCE.md).

FPM pool: `pm=dynamic`, `max_children=20`, `max_requests=500`.

## Runtime model

- Runs as `nonroot` (DHI default) — no root user exists in the image
- `read_only: true` — all writable state goes through bind mounts or tmpfs
- PHP is installed under `/usr`, with config in `/etc/php-8.4`; `/opt/php-8.4/etc/php` is a symlink to it, so the `/opt` paths below work on every DHI Alpine base
- No package manager, no Composer

## Debugging

```bash
docker exec <container-name> php-fpm -m
docker exec <container-name> php-fpm -i
```

## Adding extensions

Build against the dev variant in a multi-stage Dockerfile:

```dockerfile
FROM dhi.io/php:8.4-alpine3.24-dev AS builder
RUN pecl install redis
# OR for bundled extensions:
RUN cd $PHP_SRC_DIR/ext/intl && phpize && ./configure && make && make install

RUN extension_root="$(dirname "$(php-config --extension-dir)")" && \
    mkdir -p "/opt/dhi-extensions$extension_root" && \
    cp -a "$extension_root/." "/opt/dhi-extensions$extension_root/"

FROM dhi.io/php:8.4-alpine3.24-fpm
COPY --from=builder /opt/dhi-extensions/ /
COPY custom-ext.ini /opt/php-8.4/etc/php/conf.d/
```

Note: writing files to PHP config or extension paths in the runtime stage requires `COPY`, not `RUN` — the runtime has no root user in `/etc/passwd`.

## Compose example

```yaml
services:
  php:
    image: mxmd/php:fpm-hardened-8.4
    user: "${HOST_USER_UID:-1000}:${HOST_USER_GID:-1000}"
    read_only: true
    tmpfs:
      - /tmp
      - /run
    volumes:
      - .:/app
      - ./docker-conf/php-ini:/opt/mode/conf.d
    environment:
      - PHP_INI_SCAN_DIR=/opt/php-8.4/etc/php/conf.d:/opt/mode/conf.d
```

Mount custom ini files into `/opt/mode/conf.d` — that path is included in `PHP_INI_SCAN_DIR`.

## Craft CMS / framework notes

- Override `HOME_PATH=/app` in your compose environment — framework configs that derive `@webroot` from env vars will otherwise resolve to the host path
- `cpresources` and other writable public dirs must be accessible to the nonroot user via bind mounts
- Session writes require a writable `storage/` bind mount
