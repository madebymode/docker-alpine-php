# Get started with mxmd/php

Alpine-based PHP images for `linux/amd64` and `linux/arm64`. Start with PHP 8.6
if your application supports it. [Browse all tags on Docker Hub](https://hub.docker.com/r/mxmd/php/tags).

| If you're running… | Use this image |
| --- | --- |
| A production web app behind Nginx or another FastCGI web server | [`mxmd/php:fpm-hardened-8.6`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.6) |
| A production queue worker, scheduled task, or PHP command | [`mxmd/php:cli-hardened-8.6`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.6) |
| Composer, tests, or PHP scripts in local development or CI | [`mxmd/php:8.6-cli`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.6-cli) |
| A web app in local development | [`mxmd/php:8.6-fpm`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.6-fpm) |
| An app that needs Microsoft SQL Server drivers | [`mxmd/php:8.4-mssql-fpm`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-mssql-fpm) for web apps, [`mxmd/php:8.4-mssql-cli`](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-mssql-cli) for commands |

For PHP 8.3–8.5 alternatives, patch tags, and versions for legacy migrations,
see the [image catalog and PHP support dates](docs/images.md).

## Run PHP commands

Check PHP and Composer with the standard CLI image.

```bash
docker run --rm mxmd/php:8.6-cli php -v
docker run --rm mxmd/php:8.6-cli composer --version
```

Run an Artisan command from a Laravel project with its Composer dependencies
already installed. The hardened CLI image runs PHP directly as UID 65532.

```bash
docker run --rm --read-only --tmpfs /tmp \
  --mount "type=bind,source=$PWD,target=/app,readonly" \
  mxmd/php:cli-hardened-8.6 artisan --version
```

Commands that write to storage or cache need
[writable mounts with the right permissions](docs/usage.md#hardened-cli-in-production).

## Serve a web app with PHP-FPM

Add the PHP service to your project's `compose.yaml`.

```yaml
services:
  php:
    image: mxmd/php:fpm-hardened-8.6
    read_only: true
    tmpfs:
      - /tmp
      - /run
    volumes:
      - .:/app:ro
```

Run `docker compose up -d php`. Configure your web server on the same Compose
network to send FastCGI requests to `php:9000` with script paths under `/app`.
For production resource limits, PHP settings, and application storage, see the
[full Compose example](docs/usage.md#hardened-fpm-with-docker-compose).
For separate release environments, see
[blue-green Craft CMS with Apache and hardened FPM](docs/usage.md#blue-green-craft-cms-with-apache-and-hardened-fpm).

## Documentation

- [Runtime configuration and Compose](docs/usage.md)
- [Local builds, CI, and releases](docs/builds.md)
- [SBOMs, provenance, scanning, and OpenVEX](docs/supply-chain.md)
- [AlmaLinux security backports for legacy PHP](docs/backports.md)
- [Security policy and container hardening](SECURITY.md)
