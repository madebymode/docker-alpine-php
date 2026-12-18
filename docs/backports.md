# Legacy PHP security backports

[Get started](../README.md)

The PHP 7.2–8.1 CLI and FPM images apply selected patches from
[AlmaLinux's PHP packages](https://git.almalinux.org/rpms/php). The patch set
varies by branch and has narrower coverage than a complete vendor package or
a supported PHP release. Use these images while migrating to a
[supported PHP version](images.md#production-php-versions).

## How the images are built

The build applies the selected patches to PHP and recompiles it in two stages.

### Patcher stage

1. Starts `FROM` the official PHP Alpine image for that version (e.g. `php:8.1.34-fpm-alpine3.22`)
2. Downloads CVE/GHSA patches, cumulative `php-from-*` backports, and `php-gh<number>` prerequisites listed in the pinned `php.spec`, in spec order. A security patch name the filter doesn't recognize stops the build
3. Applies the patches to the extracted PHP source (`docker-php-source extract`)
4. Stamps the AlmaLinux commit SHA into the PHP version so `php --version` reflects the patch set (e.g. `PHP 8.1.34-1.alma.cec9b5f678e7`)
5. Recompiles every configured PHP SAPI using the original image's `./configure` flags (`php-config --configure-options`), including CGI and phpdbg when present

### Runtime stage

This stage copies the patched PHP binaries, rebuilt extensions, matching headers, and extension configuration into a fresh copy of the official base image, then installs runtime dependencies, Composer (CLI), and the entrypoint.

The pinned AlmaLinux commit SHAs are tracked in [`.github/alma-patches.json`](../.github/alma-patches.json). A daily workflow polls AlmaLinux for new commits on each EOL branch and triggers rebuilds when patches land.

Extensions are compiled against the patched PHP headers. Build checks confirm
that SOAP loads in CLI and through FPM on the FPM images. Image metadata and
`php --version` identify the AlmaLinux commit used for the build.

## Automated checks

The [automated backport checks](../.github/workflows/test-alma-backports.yml) cover
all five EOL branches in both CLI and FPM images on linux/amd64. They verify
the version of each configured SAPI and OPcache, extension loading, session
persistence, SOAP requests, bcrypt behavior, and immediate exit after memory
exhaustion with and without OPcache. They also run the PHPT tests supplied by
the selected vendor patches. The release workflow requires these checks before
publishing EOL images. Logs retain skipped tests and patches without PHPT tests
as coverage gaps. The PHP 7.2 and 7.3 patch sets described here supplied no PHPT
tests. A missing patch file or failed branch check stops the build or update.

Two vendor tests for CVE-2026-128988 need a real GBK locale, which Alpine's C
library doesn't provide. The checks list them as coverage gaps and instead
confirm that shell metacharacters stay escaped after stray multibyte bytes.

## PHP 7.4 FPM validation results

On October 24, 2026, we tested our PHP 7.4.33 FPM build on **linux/amd64** with
AlmaLinux commit `f9bae1f7c1b113362d7b210974aba3ba3caa8e64`. We ran vendor
regression tests and our own additional checks against the binaries and
extensions in the image, using disposable containers.

These checks passed:

| Area | What we verified |
| --- | --- |
| Backport version | The image metadata and both PHP binaries identify the expected patch commit. |
| Password verification | Malformed bcrypt salts and hashes are rejected. Correct passwords still verify, and incorrect passwords don't. |
| Memory exhaustion | PHP terminates before running application shutdown callbacks when its memory limit is exceeded. An older image without the mitigation failed this check. |
| Session upload progress | The backport prevents upload-progress state from being created while still accepting an ordinary file upload. An older image without the mitigation still created that state. |
| SOAP | SOAP loads in CLI and FPM. Regression tests for malformed data, cleanup after parsing errors, and unusually large names pass. |
| FPM status page | Request information is escaped in the status-page test for CVE-2026-6735. |
| FPM logging | Worker output split across the affected boundaries is handled correctly in the tests for CVE-2024-9026. |
| HTTP and URLs | Selected tests pass for URL validation, malformed response headers, redirects, and header injection through proxy requests. |
| Database drivers | MySQL response-parsing tests pass for known buffer overreads. SQLite rejects an oversized value rather than returning it unquoted. |
| Archives, images, and XML | Selected tests pass for archive bounds errors, image metadata memory exposure, and XML parsing errors. |

Some tests couldn't run because they needed a different platform or additional
services or extensions. We treat those as gaps in coverage. The passing tests
give us evidence that the selected fixes work under the conditions tested;
they don't establish that every vulnerability in these areas is covered.

We also checked a platform difference in bcrypt's error response without
relaxing the password-verification checks. Tests that allocate large amounts
of memory were rerun with enough container memory to let them finish.

## Run the upstream regression tests yourself

You can run the public regression tests against the image and architecture
you deploy. You don't need our local test tooling to get them.

Start with the commit for your PHP branch in
[`.github/alma-patches.json`](../.github/alma-patches.json). The
[`php.spec` file for the tested PHP 7.4 commit][php74-spec] lists the patches
in the order they are applied. The patches include `.phpt` tests and supporting
files where available. Here are some of the tests we used:

| Area | Public regression sources |
| --- | --- |
| Malformed bcrypt salts and short hashes | [CVE-2023-0567 patch and tests][bcrypt-tests] |
| SOAP parsing and object cleanup | [CVE-2026-6722][soap-map-tests], [CVE-2026-7261][soap-cleanup-tests], [CVE-2026-7262][soap-value-tests] |
| Large SOAP names | [CVE-2025-6491 patch and test][soap-large-tests] |
| FPM status-page output | [CVE-2026-6735 patch and test][fpm-status-tests] |
| FPM worker-output logging | [CVE-2024-9026 patch and tests][fpm-log-tests] |

Start with a writable copy of the matching PHP source and apply the selected
patches in spec order. Keep the tests and their supporting files together.
Use PHP's [`run-tests.php` runner][php-test-runner] to run them against the
**PHP binary in your image**. Running a `.phpt` file directly with `php` won't
perform the expected-output checks.

For example, inside a disposable container using your image, run this from
the prepared PHP source directory:

```sh
php run-tests.php -q -p /usr/local/bin/php \
  ext/standard/tests/crypt/bcrypt_salt_dollar.phpt
```

Use the runner for your PHP branch and enable the extensions each test needs.
Run FPM tests on a backported FPM image with its own FPM binary, as an
unprivileged user. Keep application data out of the test container: some tests
exhaust memory or terminate workers. The largest SOAP test needed an 8 GiB
container memory limit in our run.

Read the reasons for failures and skips. For example, Alpine may return `*`
where the bcrypt test expects `*0`. Both can indicate failure, but check that
invalid hashes are rejected and valid passwords still work before accepting
the difference. That is what we checked in our validation.

For PHP2Shell, see the [vendor's mitigation][php2shell-backport] and
[Assetnote's scanner][php2shell-scanner]. You can run the scanner against your
own disposable deployment, but read its results alongside the regression
checks. A scan that finds nothing may simply have lost contact with a worker.

## Coverage gaps

- We tested the PHP 7.4 FPM build identified above. Those results don't cover
  every tag, PHP version, architecture, or later rebuild.
- Tests we couldn't run, and patches without regression tests, remain gaps in
  coverage.
- Our PHP2Shell checks ran through CLI and its development server. They verify
  specific mitigation behavior, but don't cover every path involved in
  CVE-2026-109618 and CVE-2026-109619 or FPM worker recovery after memory exhaustion.
- These checks cannot guarantee an image is free of vulnerabilities. Your
  application, dependencies, configuration, and deployment still need their
  own security review.

## References

- [AlmaLinux PHP specification][php74-spec] for the exact PHP 7.4 commit tested
- [PHP's PHPT test runner][php-test-runner] for PHP 7.4.33
- [PHP2Shell vendor mitigation][php2shell-backport] and [Assetnote's scanner][php2shell-scanner]

[php74-spec]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SPECS/php.spec
[bcrypt-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2023-0567.patch
[soap-map-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2026-6722.patch
[soap-cleanup-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2026-7261.patch
[soap-value-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2026-7262.patch
[soap-large-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2025-6491.patch
[fpm-status-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2026-6735.patch
[fpm-log-tests]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2024-9026.patch
[php2shell-backport]: https://git.almalinux.org/rpms/php/raw/commit/f9bae1f7c1b113362d7b210974aba3ba3caa8e64/SOURCES/php-cve-2026-109618-109619.patch
[php-test-runner]: https://github.com/php/php-src/blob/php-7.4.33/run-tests.php
[php2shell-scanner]: https://github.com/assetnote/php2shell-scanner
