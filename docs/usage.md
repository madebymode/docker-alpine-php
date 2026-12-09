# Running PHP images

[Get started](../README.md)

## Hardened FPM with Docker Compose

Use nonzero UID and GID values for the container user. Set
`PHP_CONTAINER_MEMORY_LIMIT` in your shell or Compose `.env` file to a measured
budget for the entire FPM pool. Tune `pm.max_children` to fit that budget. PHP's
`memory_limit` applies to each script.

Save this as `compose.yaml` in your project root and run `docker compose up -d php`.

```yaml
services:
  php:
    image: mxmd/php:fpm-hardened-8.6
    user: "${HOST_USER_UID:-1000}:${HOST_USER_GID:-1000}"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    mem_limit: "${PHP_CONTAINER_MEMORY_LIMIT:?Set a memory budget for the FPM container}"
    cpus: "1.0"
    pids_limit: 128
    read_only: true
    tmpfs:
      - /tmp
      - /run
    expose:
      - "9000"
    volumes:
      - .:/app:ro
      - ./docker-conf/php-ini:/opt/mode/conf.d:ro
```

The project is mounted at `/app`. PHP loads custom `.ini` files from
`./docker-conf/php-ini` via `/opt/mode/conf.d`. The built-in healthcheck uses the
`fcgi-health` probe over FastCGI. Point your web server's FastCGI upstream at `php:9000`.

Mount only the application's required storage/cache directories writable.
See [production filesystem guidance and examples](../SECURITY.md#limit-writable-files-in-production)
for Laravel and Craft CMS layouts, persistence, and permissions, and
[container security settings](../SECURITY.md#run-containers-with-fewer-privileges)
for the Docker daemon default and runtime checks.

See the per-version READMEs for more examples.

[fpm-hardened/8.6](../fpm-hardened/8.6/README.md) · [fpm-hardened/8.5](../fpm-hardened/8.5/README.md) · [fpm-hardened/8.4](../fpm-hardened/8.4/README.md) · [fpm-hardened/8.3](../fpm-hardened/8.3/README.md) · [fpm-hardened/8.2](../fpm-hardened/8.2/README.md)

## Blue-green Craft CMS with Apache and hardened FPM

Run one Apache and PHP-FPM pair per color. Apache joins the edge proxy network
and forwards PHP requests to `php:9000` on that color's Compose network. Give
each color a distinct Compose project name so each Apache resolves `php` to
its own FPM service. The example uses PHP 8.6 and a Craft site with its document
root at `/app/public`.

On an SELinux-capable host, [enable SELinux in Docker Engine](../SECURITY.md#enable-selinux-in-docker-engine)
and label the bind mounts for the containers that share them.

```yaml
services:
  httpd:
    image: mxmd/httpd:2.4-hardened-nonroot
    security_opt:
      - no-new-privileges:true
    read_only: true
    tmpfs:
      - /tmp
    volumes:
      - "${RELEASE_DIR:?Set a release directory}:/app:ro"
      - ./docker-conf/vhosts:/usr/local/apache2/conf/vhosts:ro
      - ./shared/uploads:/app/public/uploads:ro
      - ./shared/cache:/app/public/cache:ro
      - "./runtime/${DEPLOYMENT_COLOR:?Set blue or green}/cpresources:/app/public/cpresources:ro"
    networks:
      default:
      edge:
        aliases:
          - "craft-${DEPLOYMENT_COLOR:?Set blue or green}"

  php:
    image: mxmd/php:fpm-hardened-8.6
    user: "${HOST_USER_UID:-1000}:${HOST_USER_GID:-1000}"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    mem_limit: "${PHP_CONTAINER_MEMORY_LIMIT:?Set the FPM memory budget}"
    read_only: true
    tmpfs:
      - /tmp
      - /run
    volumes:
      - "${RELEASE_DIR:?Set a release directory}:/app:ro"
      - ./docker-conf/php-ini:/opt/mode/conf.d:ro
      - ./shared/storage:/app/storage:rw
      - ./shared/uploads:/app/public/uploads:rw
      - ./shared/cache:/app/public/cache:rw
      - "./runtime/${DEPLOYMENT_COLOR:?Set blue or green}/cpresources:/app/public/cpresources:rw"

networks:
  edge:
    external: true
    name: "${EDGE_NETWORK:-traefik-public}"
```

1. Put the built application and its dependencies in `RELEASE_DIR`. Create the
   writable directories before startup and give the configured PHP UID and GID
   write access. Apache needs read access to public assets. Keep
   `cpresources` separate by color so each release can generate its assets
   independently. Share storage, uploads, and caches only where the two releases
   can safely read and write the same data.
2. Configure the Apache vhost to listen on port `8080`, serve `/app/public`, and
   use `mod_proxy_fcgi` to send PHP requests to `php:9000` using the same
   `/app/public` script paths. Block script execution in writable public
   directories. Provide application secrets through your deployment and add any
   other [writable paths Craft requires](../SECURITY.md#example-craft-cms-writable-paths).
3. Start each color with its own release directory. For example, with the
   Compose file saved as `compose.yaml` and the memory budget set:

   ```bash
   DEPLOYMENT_COLOR=blue RELEASE_DIR=/srv/craft/releases/blue \
     docker compose -p craft-blue up -d --wait
   ```

   For green, use `DEPLOYMENT_COLOR=green`, its release path, and
   `-p craft-green`. Point the edge proxy at `craft-blue:8080` or
   `craft-green:8080`. Check an HTTP route that exercises Craft and FPM before
   switching traffic. The built-in FPM probe checks FastCGI inside the container.

## Host UID and GID

Set these variables before starting Compose to match the owner of your
bind-mounted project files.

```bash
export HOST_USER_UID="$(id -u)"
export HOST_USER_GID="$(id -g)"
export DOCKER_USER="$HOST_USER_UID:$HOST_USER_GID"
```

To keep the settings across sessions, add them to your shell startup file
(for example, `~/.bash_profile` for Bash).

## Standard image configuration

For standard FPM, set `HOST_ENV=production` to activate OPcache and production
`php.ini` settings. Hardened FPM includes its own
[performance defaults](../fpm-hardened/PERFORMANCE.md).

## Optional EXIF Extension

All standard CLI and FPM variants, including MSSQL, compile EXIF as a shared
extension. Like SOAP, EXIF is disabled by default and the entrypoint switches its
configuration between `docker-php-ext-exif.ini` and `docker-php-ext-exif.disabled`.
Enable it on each service that needs it by setting `PHP_ENABLE_EXIF=true` or
`PHP_ENABLE_EXIF=1`. Other values disable it.

```yaml
environment:
  PHP_ENABLE_EXIF: "true"
```

Recreate existing containers after changing the variable. Applications requiring
`ext-exif` need it enabled for Composer and other CLI commands as well as FPM.

Hardened FPM images already include and enable EXIF. Their configuration is
independent of the standard images' entrypoint toggle.

## Hardened CLI in production

PHP runs directly as UID and GID 65532. Build application dependencies,
including Composer packages, in a separate build stage and include them with
your application.

Mount any directories the application needs to write, such as Laravel's
`storage/`, with permissions for UID 65532. Mount additional INI files at
`/opt/mode/conf.d` to configure PHP. If you override `PHP_INI_SCAN_DIR`, keep
the base image configuration directory in the scan path.

See the [Artisan example](../README.md#run-php-commands).
