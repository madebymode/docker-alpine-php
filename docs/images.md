# PHP image versions and tags

[Get started](../README.md)

## Production PHP versions

Use hardened FPM for web applications and hardened CLI for workers and scheduled
jobs. Start with PHP 8.6 when your application and dependencies support it.

| PHP | Hardened FPM image | Upstream security support through |
| --- | --- | --- |
| 8.6 | `mxmd/php:fpm-hardened-8.6` | December 31, 2030 |
| 8.5 | `mxmd/php:fpm-hardened-8.5` | December 31, 2029 |
| 8.4 | `mxmd/php:fpm-hardened-8.4` | December 31, 2028 |
| 8.3 | `mxmd/php:fpm-hardened-8.3` | December 31, 2027 |

PHP 8.2 reaches end of life on December 31, 2026. Starting in 2027, keeping PHP 8.2 or older patched requires downstream backports. Use those branches only while migrating to a supported release. [PHP support schedule](https://www.php.net/supported-versions.php)

Backports can compile and pass existing tests while leaving the vulnerability reachable or introducing a regression. Use traceable vendor patches where available, have a maintainer review the patch and its prerequisites, and run targeted regression tests against the exact image you deploy. [Backport validation and coverage gaps](backports.md)

## Available versions

### Recommended for 2027

- [8.6-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.6-cli), [8.6-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.6-fpm), [fpm-hardened-8.6](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.6), [cli-hardened-8.6](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.6)
- [8.5-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.5-cli), [8.5-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.5-fpm), [fpm-hardened-8.5](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.5), [cli-hardened-8.5](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.5)
- [8.4-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-cli), [8.4-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-fpm), [fpm-hardened-8.4](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.4), [cli-hardened-8.4](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.4)
- [8.3-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.3-cli), [8.3-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.3-fpm), [fpm-hardened-8.3](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.3), [cli-hardened-8.3](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.3)

### SQL Server on PHP 8.4

- [8.4-mssql-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-mssql-cli), [8.4-mssql-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.4-mssql-fpm)

### PHP 8.2

- [8.2-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.2-cli), [8.2-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.2-fpm), [fpm-hardened-8.2](https://hub.docker.com/r/mxmd/php/tags?page=1&name=fpm-hardened-8.2), [cli-hardened-8.2](https://hub.docker.com/r/mxmd/php/tags?page=1&name=cli-hardened-8.2)

### End-of-life versions with selected AlmaLinux backports

- [8.1-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.1-cli), [8.1-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.1-fpm)
- [8.0-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.0-cli), [8.0-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=8.0-fpm)
- [7.4-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.4-cli), [7.4-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.4-fpm)
- [7.3-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.3-cli), [7.3-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.3-fpm)
- [7.2-cli](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.2-cli), [7.2-fpm](https://hub.docker.com/r/mxmd/php/tags?page=1&name=7.2-fpm)

## Tag formats

For standard images, `8.6-cli` and `8.6-fpm` follow the latest build in the
PHP 8.6 series. Use a patch tag such as `8.6.0-fpm` to select a specific PHP
patch version. Hardened images use tags such as `fpm-hardened-8.6` and
`cli-hardened-8.6`. Pin an image by digest to pull the same build each time.

```bash
docker pull mxmd/php:8.6.0-fpm
```

See [all tags on Docker Hub](https://hub.docker.com/r/mxmd/php/tags).

For timestamped tags and digest releases, see the [release workflow guide](builds.md#tags-and-releases).
