# Building and publishing PHP images

[Get started](../README.md)

## Building Locally

The Docker scripts use `docker buildx build --load` with a shared `docker-container` builder named `local-buildkit`. For EOL versions they read the AlmaLinux commit SHA from `.github/alma-patches.json` and pass it as `ALMA_COMMIT`. If `DOCKER_HOST` is set, the scripts create a dedicated Buildx context to preserve TLS configuration for remote daemons.

Authenticate with `docker login dhi.io` before building hardened images locally.
On macOS, the Docker build scripts require GNU date (`brew install coreutils`).

### Flags

| Flag | Description |
| --- | --- |
| `--type TYPE` | Image family (`cli`, `fpm`, `cli-hardened`, or `fpm-hardened`) |
| `--version VERSION` | PHP version directory (e.g. `8.5`, `7.4`) |
| `--all` | Build every discovered image directory |
| `--force` | Skip the 24-hour recency check and rebuild unconditionally |
| `--platform PLATFORM` | Override target platform (default: `linux/amd64`) |
| `--proof-dir DIR` | Export a second OCI artifact tarball with `provenance=mode=max` and `sbom=true` |

`--load` builds do not attach provenance attestations to the local image store; `--proof-dir` writes them as an OCI artifact on disk instead.

### `local-single-arch.sh` — single-platform build

```bash
# Build a specific image
./local-single-arch.sh --type cli --version 8.5

# Force rebuild with proof artifacts
./local-single-arch.sh --type fpm --version 7.4 --force --proof-dir ./out/proof

# Build all images
./local-single-arch.sh --all
```

### `buildx-local.sh` — multi-architecture build

```bash
# Single image
./buildx-local.sh --type fpm --version 8.5

# Multi-arch (installs QEMU emulation automatically and needs a compatible image store)
./buildx-local.sh --type cli --version 8.5 --platform linux/amd64,linux/arm64

# All images
./buildx-local.sh --all
```

### Podman-native builds

The Podman scripts do not depend on a `docker` alias or Docker Buildx. On macOS,
start the Podman virtual machine before building:

```bash
podman machine start
```

Build a normal local image with a single target platform:

```bash
./podman-local.sh --type cli --version 8.5
./podman-local.sh --all --force
```

Build a local Podman manifest list for multiple target platforms:

```bash
./podman-multiarch.sh --type cli --version 8.5 \
  --platform linux/amd64,linux/arm64
./podman-multiarch.sh --all
```

Both scripts accept the flags listed above. With Podman, `--proof-dir` exports
an OCI archive of the image or manifest list; it does not add Buildx provenance
or SBOM attestations. A multi-architecture build is kept as a local manifest
list and can be published with `podman manifest push --all`.

## How Images Are Built

### Standard images built from official PHP bases (8.2–8.6)

Standard CLI and FPM images are built directly from the [official PHP Alpine images](https://hub.docker.com/_/php) on Docker Hub. The base image provides PHP compiled and configured by the PHP Docker maintainers; this repo adds the extensions, tooling, and entrypoint needed for typical Laravel/PHP application stacks.

Standard CLI and FPM images for PHP 8.2–8.6 use Alpine 3.25. The PHP 8.4 MSSQL variants use Alpine 3.24, which is listed in the [Microsoft ODBC Driver support matrix](https://learn.microsoft.com/sql/connect/odbc/linux-mac/system-requirements).

Each `.env` file in `cli/<version>/` and `fpm/<version>/` pins the PHP patch version and Alpine line. A daily workflow checks Docker Hub for upstream patch releases (e.g. `8.5.11` → `8.5.12`) and automatically bumps the version, commits, and triggers a rebuild.

### Legacy PHP (7.2–8.1)

These images rebuild PHP with selected AlmaLinux patches. See the
[backport build process](backports.md#how-the-images-are-built).

### Hardened CLI (`cli-hardened`)

The build compiles extensions in the DHI PHP dev image and copies the artifacts
into the matching minimal DHI PHP CLI runtime. See [hardened CLI configuration](usage.md#hardened-cli-in-production).

### Hardened FPM (`fpm-hardened`)

Hardened images use [CIS Docker Hardened Images (DHI)](https://dhi.io) as both the build and runtime base. The build follows a three-stage pattern:

1. **Builder** (`dhi.io/php:<version>-alpine<alpine>-dev`): compiles PHP extensions from source using `phpize`, collects runtime `.so` files and their transitive library dependencies
2. **Go builder** (`golang:alpine`): compiles a static `fcgi-health` binary used as the FPM health probe
3. **Runtime** (`dhi.io/php:<version>-alpine<alpine>-fpm`): a CIS-hardened, non-root, read-only base — copies only the compiled extension artifacts, runtime libraries, and the health probe

The DHI PHP stages use the Alpine line set by each version's `ALPINE_VERSION` in its `.env` (see [Which DHI Alpine base the hardened images use](#which-dhi-alpine-base-the-hardened-images-use)). The Go stage uses Alpine 3.25 and copies only the statically linked probe into the runtime.

#### Which DHI Alpine base the hardened images use

Each hardened version picks its DHI base with `ALPINE_VERSION` in its `.env`. The default is **alpine3.24**. When PHP ships a security release, we temporarily move the affected versions to **alpine3.22**, then move them back once DHI publishes the same PHP release on 3.24.

Current state (17 December 2026 security release):

| PHP | Base | Why |
|---|---|---|
| 8.2, 8.3, 8.4, 8.5, 8.6 | alpine3.24 | DHI published 8.2.37, 8.3.38, 8.4.29, 8.5.14 and 8.6.1 on 3.24; all moved back the same day |

**Why move to 3.22 during a PHP security release:** DHI's 3.22 images get PHP security releases roughly 10 to 11 hours before its 3.24 images. With a critical CVE, that is 10 to 11 fewer hours running a known-vulnerable PHP once the fix is public. The details are in [docker-hardened-images/catalog#801](https://github.com/docker-hardened-images/catalog/issues/801), especially [this comment](https://github.com/docker-hardened-images/catalog/issues/801#issuecomment-7813450571).

DHI builds PHP in two different ways:

- **alpine3.22**: the image definition compiles PHP from the php.net tarball itself. A PHP release reaches these images as soon as DHI commits the version bump.
- **alpine3.23 and alpine3.24**: the image installs a `pkg-php` package pinned to an exact version (e.g. `php-8.5=8.5.13-r0`). DHI first publishes the new package, and the images only rebuild after a second commit bumps that pin.

The second bump is where the wait comes from. For the 19 November 2026 security release (14:00 UTC), DHI's 3.22 images were patched about 1.5 hours after upstream (15:25–15:47 UTC). Its alpine3.24 images arrived at 00:10–02:47 UTC the next day, roughly 9 to 11 hours behind 3.22. The 17 December 2026 release (CVE-2026-128988 and others) followed the same pattern: 3.22 was patched within about 1.5 hours, while 3.23 and 3.24 were still on the previous release hours later.

To see what DHI has shipped, check its [log repo](https://github.com/docker-hardened-images/log/commits/main/dhi/php) or inspect the registry directly; the Docker Hub catalog page lags behind the registry.

```bash
docker buildx imagetools inspect dhi.io/php:8.5-alpine3.22
```

The two layouts differ, so the Dockerfiles avoid hardcoding either one:

| | alpine3.22 | alpine3.23+ |
|---|---|---|
| PHP prefix | `/opt/php-<major>` | `/usr` (with `/opt/php-<major>` symlinks) |
| Config / scan dir | `/opt/php-<major>/etc/php/conf.d` | `/etc/php-<major>/conf.d` |
| CLI binary | `/opt/php-<major>/bin/php` | `/usr/bin/php` |
| `php` CLI in the `-fpm` image | not included | `/usr/bin/php` |

The images use `/opt/php-<major>/...` paths, `php` resolved through `PATH`, and `php-config` / `PHP_CONFIG_FILE_SCAN_DIR` at build time, so either base works. Downstream compose files should set `PHP_INI_SCAN_DIR=/opt/php-<major>/etc/php/conf.d:/opt/mode/conf.d`, or leave it unset; the image sets that value itself.

**Why not stay on 3.22:** Alpine 3.22's `libcurl` (8.14.1-r4) carries critical CVE findings in Docker Scout (for example CVE-2026-9079) that are not fixed on that branch. Snyk does not flag them, but PHP's curl extension loads this library, so any `curl_*` or Guzzle request uses it. The alpine3.24 base has no curl findings.

**To switch a version's base:** change `ALPINE_VERSION` in both `cli-hardened/<major>/.env` and `fpm-hardened/<major>/.env` and the `ARG ALPINE_VERSION` default in `cli-hardened/<major>/Dockerfile`. Then replace that major's three `<major>-alpine<ver>[-dev|-fpm]` keys in `.github/dhi-digests.json`, and update the base names in `fpm-hardened/<major>/README.md`. Check the registry, not the Hub page, before moving back: every runtime, `-dev` and `-fpm` tag must report the patched `PHP_VERSION`. Publish only the switched versions with `gh workflow run build-dhi.yml --ref master -f versions="8.3 8.4"`.

The DHI base image digests are pinned in [`.github/dhi-digests.json`](../.github/dhi-digests.json) and updated daily. A digest change triggers a full rebuild of all hardened versions.

All hardened FPM versions set a 512 MB per-script PHP memory limit and share
production OPcache settings: OPcache enabled, 256 MB
cache, 32 MB interned strings, 32,531 script keys, timestamp checks disabled, and
JIT disabled with no JIT buffer. Deploy into a fresh FPM container so code changes
take effect. See [performance defaults, overrides, and monitoring](../fpm-hardened/PERFORMANCE.md).

## CI / Automation

The workflows discover image directories by finding any subdirectory with both a `.env` and a `Dockerfile`. Full builds include CLI/FPM for PHP 7.2–8.6, the 8.4 MSSQL variants, and hardened CLI and FPM for PHP 8.2–8.6. Each build reads its PHP version, Alpine line, and tag settings from the `.env` file.

### Workflow Overview

| Workflow | Trigger | Behavior |
| --- | --- | --- |
| [Test Builds](../.github/workflows/test-build.yml) | Push to `dev`; PR targeting `master` | Validates all discovered images with amd64 and arm64 builds; runs hardened PHP extension smoke tests on amd64. |
| [Build Docker Images](../.github/workflows/release.yml) | Push to `master`; manual; reusable call | Builds and publishes all discovered images (or a selected subset). Publishes SBOM attestations, provenance, image tags, and GitHub releases. |
| [Build DHI Images](../.github/workflows/build-dhi.yml) | Manual; called by DHI update checker | Calls the release workflow for `fpm-hardened` and `cli-hardened`. |
| [Check AlmaLinux PHP Security Patches](../.github/workflows/check-alma-patches.yml) | Daily **08:00 UTC**; manual | Polls AlmaLinux's `rpms/php` for new commits on EOL branches (7.2–8.1). Updates `.github/alma-patches.json` and rebuilds all EOL images when patches change. |
| [Test AlmaLinux PHP backports](../.github/workflows/test-alma-backports.yml) | Relevant PRs; manual | Builds patched PHP and extensions for every EOL branch, CLI and FPM, and runs vendor PHPT regression tests on amd64. |
| [Update PHP Alpine Versions](../.github/workflows/update-php-alpine-versions.yml) | Daily **09:00 UTC**; manual | Checks Docker Hub for upstream PHP patch releases; bumps `.env` files and rebuilds affected images. |
| [Check DHI Base Image Updates](../.github/workflows/check-dhi-updates.yml) | Daily **10:00 UTC**; manual | Inspects DHI builder/runtime digests; commits changes to `dhi-digests.json` and rebuilds all hardened images when digests change. |
| [Scan Docker Images for Fixes](../.github/workflows/scan-docker-images.yml) | Daily **11:00 UTC**; manual | Runs Docker Scout across all published tags (both architectures). Selects rebuilds based on fixable CVEs and verified VEX for hardened images. |

### Tags and Releases

| Image family | Published tags |
| --- | --- |
| Standard CLI/FPM | `8.5.12-cli`, `8.5-cli`, `8.5.12-fpm`, `8.5-fpm` |
| MSSQL | `8.4.27-mssql-cli`, `8.4-mssql-cli` (and `-fpm` variants) |
| Hardened FPM | `fpm-hardened-8.5` |
| Hardened CLI | `cli-hardened-8.6` |

Each tag also gets a timestamped variant (`-YYYYMMDDHHMM`). GitHub Releases are created for new tag prefixes and for each new published manifest digest. Digest releases include the Docker digest, all published tags, and digest-pinned pull references.

### Automated Updates

**AlmaLinux patch checker** — queries the Gitea API for the HEAD commit of each EOL branch (`a8-stream-7.2`, `a8-stream-7.3`, `a8-stream-7.4`, `a9` for PHP 8.0, and `a9-stream-8.1`). A new commit updates `.github/alma-patches.json` and triggers EOL image rebuilds. To rebuild only some images by hand, pass `image_matrix` to the release workflow:

```sh
gh workflow run release.yml --ref master \
  -f image_matrix='[{"type":"cli","version":"7.4"},{"type":"fpm","version":"7.4"}]'
```

**PHP version updater** — reads Docker official-images metadata, matches each tracked PHP `major.minor` + Alpine line, and bumps the `PHP_VERSION` field in matching `.env` files. Only affected directories are passed to the release workflow.

**DHI digest checker** — inspects the `dev` and `fpm` DHI base tags for every hardened version. Changed digests are committed to `.github/dhi-digests.json`; any change rebuilds all hardened versions.

All three updaters commit directly to `master` and hand off to the release workflow only after a successful push.

### Hardened Image Smoke Tests

After publishing, the release workflow pulls the amd64 hardened FPM image and verifies these extensions are loaded: `bcmath`, `bz2`, `exif`, `gd`, `mysqli`, `pdo_mysql`, `zip`. Both workflows also start an isolated, read-only FPM container and make three FastCGI requests to verify the effective performance settings, the 512 MB script limit, Craft-required PHP extensions, active OPcache, and disabled JIT with no buffer. The test workflow checks a locally loaded build. Smoke tests run on amd64 only; the build itself covers both architectures.

Run the FPM performance check locally against a built image:

```bash
bash tests/fpm-performance/run.sh mxmd/php:fpm-hardened-8.2
```

The check uses a disposable anonymous volume and removes its container and volume on exit. It does not need a host port or access to an application.

### Updating Pinned MSSQL Driver Versions

The MSSQL variants download the Microsoft ODBC driver and `mssql-tools18` at hardcoded versions. These are **not updated by automatic rebuilds** — a CVE in `msodbcsql18` or `mssql-tools18` requires a manual bump.

Find the latest version on the [Microsoft ODBC driver for SQL Server (Alpine) install page](https://learn.microsoft.com/en-us/sql/connect/odbc/linux-mac/installing-the-microsoft-odbc-driver-for-sql-server?view=sql-server-ver17&tabs=alpine18-install), then update these `ARG` lines in both `fpm/8.4-mssql/Dockerfile` and `cli/8.4-mssql/Dockerfile`:

```dockerfile
ARG MSSQL_VERSION=<new-version>   # e.g. 18.7.1.1-1
ARG ODBC_GUID=<new-odbc-guid>     # from the msodbcsql18 download URL
ARG TOOLS_GUID=<new-tools-guid>   # from the mssql-tools18 download URL
```

The GUIDs are the UUID path segments in the `download.microsoft.com/download/<GUID>/` URLs shown in the Microsoft install docs.

### Running Workflows Manually

Open the **Actions** tab, select a workflow, and choose **Run workflow**. For a full publish, use **Build Docker Images** and leave `fresh_build` enabled to rerun package upgrades. Standard CLI/FPM builds always pull their base tags, including test builds. DHI builder/runtime references remain pinned to the recorded digests. Use **Build DHI Images** to publish the hardened families. The update and scan workflows check for upstream changes. **Test Builds** runs automatically on pushes to `dev` and PRs targeting `master`.

The scan-selection regression tests can be run locally:

```bash
python3 -m unittest discover -s .github/scripts -p 'test_*.py' -v
```

### Credentials and Permissions

| Credential | Use |
| --- | --- |
| `DOCKER_HUB_USERNAME` | Log in to Docker Hub and DHI |
| `DOCKER_HUB_ACCESS_TOKEN` | Pull DHI bases, publish to `mxmd/php`, authenticate Docker Scout |
| `GITHUB_TOKEN` | Supplied automatically; used for update commits and GitHub releases |

Build/test jobs use read-only repository permissions. Update and publish jobs request `contents: write`. The Scout scan job uses read access; its rebuild job requests write access for releases.
