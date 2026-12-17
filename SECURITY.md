# Security

## Legacy PHP and security backports

See the [backport guide](docs/backports.md) for the AlmaLinux patch process,
validation results, regression tests, and coverage gaps.

## Run containers with fewer privileges

Use the [OWASP Docker Security Cheat Sheet][owasp-docker] as a deployment
baseline: run as a non-root user, drop capabilities, prevent privilege
escalation, and limit what the container can access.

### Set a Docker daemon default

On a Linux Docker Engine host, merge these settings into
`/etc/docker/daemon.json`:

```json
{
  "no-new-privileges": true,
  "log-level": "info"
}
```

`no-new-privileges` prevents processes from gaining privileges through setuid,
setgid, or file capabilities when executing a program. It doesn't remove
privileges a process already has, so still run PHP as a non-root user. Docker
supports this as a [default for new containers][docker-daemon]; it doesn't
retrofit containers that are already running.

Keep your existing daemon settings, then validate the combined file:

```sh
sudo dockerd --validate --config-file=/etc/docker/daemon.json
```

Restart Docker during a maintenance window and recreate the affected
containers. For Docker Desktop, merge the settings through **Settings → Docker
Engine**. This is a default, not an enforced policy against someone who can
control the Docker daemon. Keep the per-service settings below so they travel
with your deployment.

### Enable SELinux in Docker Engine

On SELinux-capable Linux hosts, we also recommend running SELinux in enforcing
mode and enabling SELinux support in the Docker daemon. SELinux adds host
policy checks to limit what container processes can access, including files
on bind mounts. Confirm that `getenforce` returns `Enforcing` and that your
distribution's SELinux container policy is installed. [SELinux host guidance][selinux-host]

Merge `"selinux-enabled": true` into `/etc/docker/daemon.json` alongside the
settings above. Validate the combined file with `dockerd --validate`, restart
Docker during a maintenance window, then check the daemon's security options
and recreate the affected containers. [Docker daemon configuration][docker-daemon]

```sh
sudo dockerd --validate --config-file=/etc/docker/daemon.json
docker info --format '{{json .SecurityOptions}}'
```

Look for `name=selinux` in Docker's output. Use SELinux labels appropriate to
each application bind mount. In Docker Compose, `:z` marks a path shared
between containers, such as uploads mounted by Apache and FPM. Use `:Z` for a
path private to one container. Relabeling changes the host path, so limit it to
application directories. [Docker bind-mount labeling][docker-selinux-labels]

### Run PHP as a non-root user

Set an explicit, nonzero UID/GID with Compose's `user` setting or
`docker run --user 1000:1000`. The examples below use `1000:1000`; choose IDs
that own your writable storage and cache directories. Run the FPM master and
its workers as that user, rather than relying only on a root master dropping
privileges for workers.

The hardened images support this model. For standard and backported images,
prepare PHP configuration and user/group IDs when building a derived image,
then launch FPM directly without the entrypoint's configuration and account
changes. Those startup operations need privileges that this setup removes.
FPM listens on port 9000, so it doesn't need permission to bind privileged ports.

Docker's [rootless mode][docker-rootless] also reduces the daemon's host
privileges. It is worth considering where supported, while still selecting a
non-root user inside the container.

### Keep the other isolation controls in place

- Drop all capabilities with `cap_drop: [ALL]`. Add back only a capability your
  application demonstrably needs; don't use `privileged: true`.
- Keep Docker's [default seccomp profile][docker-seccomp] and the host's
  AppArmor or SELinux policy enabled. Avoid `unconfined` profiles.
- Set memory, CPU, and process limits for the workload. Size the container
  memory budget for its FPM pool, rather than copying a fixed value.
  [Docker's resource-limit guidance][docker-resources] explains the tradeoffs.
- Keep the host kernel, Docker, images, and application dependencies updated.
  Scan builds, pin deployment digests, and review updates before deploying them.
- Keep FPM on a private application network with its web server. Don't publish
  port 9000 to the internet. Check Docker's actual port exposure and firewall
  behavior rather than relying on host firewall defaults.
- Don't mount the Docker socket, host root filesystem, or unnecessary devices
  into PHP containers. A read-only socket mount still allows Docker API calls.
  Protect [remote Docker access][docker-socket] with SSH or mutual TLS.
- Supply credentials through your platform's secret mechanism, and keep them
  out of images, source control, and logs. Grant PHP access only to the secrets
  and application data it needs.

## Limit writable files in production

Keep application code, dependencies, and configuration read-only. Allow writes
only where the application needs to store uploads, sessions, cache, or other
runtime data. This makes it harder for a compromised process to change deployed
files. The process can still read or modify anything its permissions allow.

Compose's `read_only: true` protects the container's root filesystem. Bind
mounts need their own `:ro` setting; a writable application mount remains
writable even when the root filesystem is read-only. See the
[Docker Compose reference](https://docs.docker.com/reference/compose-file/services/#read_only).

### Example: hardened FPM with Laravel storage

For Laravel, keep the application read-only and allow writes to `storage` and
`bootstrap/cache`, following
[Laravel's directory requirements](https://laravel.com/framework/docs/deployment#directory-permissions).
Choose an image compatible with your application; pin its digest for deployment.

```yaml
services:
  php:
    image: mxmd/php:fpm-hardened-8.5
    user: "1000:1000"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    mem_limit: "${PHP_CONTAINER_MEMORY_LIMIT:?Set a memory budget for the FPM container}"
    cpus: "1.0"
    pids_limit: 128
    read_only: true
    working_dir: /app
    tmpfs:
      - /tmp:rw,nosuid,nodev,size=128m,mode=1777
      - /run:rw,nosuid,nodev,size=16m,uid=1000,gid=1000,mode=0755
    volumes:
      - ./app:/app:ro
      - ./app/storage:/app/storage:rw
      - ./app/bootstrap/cache:/app/bootstrap/cache:rw
      - ./docker-conf/php-ini:/opt/mode/conf.d:ro
    expose:
      - "9000"
```

Set `PHP_CONTAINER_MEMORY_LIMIT` in your shell or Compose `.env` file before
starting the service. It caps the **whole container**, including all FPM
workers, shared caches, and tmpfs use. PHP's
[`memory_limit`](https://www.php.net/manual/en/ini.core.php#ini.memory-limit)
limits allocations by an individual script; it is a separate setting.

Measure worker memory under representative load, choose `pm.max_children`
accordingly, and leave room for the master process, OPcache, native allocations,
and temporary files. The baked-in pool allows up to 20 workers; reduce that
count for a small container budget. The example deliberately requires you to
choose a budget instead of supplying a universal default.

The corresponding `docker run` settings are `--user 1000:1000`,
`--security-opt no-new-privileges=true`, `--cap-drop ALL`, `--read-only`,
`--memory "$PHP_CONTAINER_MEMORY_LIMIT"`, `--cpus 1`, and `--pids-limit 128`,
together with the required
mounts and tmpfs paths.

After starting the service, you can inspect the main process without needing
a shell or PHP CLI in the hardened image. Join its PID namespace from a
throwaway container instead:

```sh
docker run --rm --pid "container:$(docker compose ps -q php)" alpine:3.22 \
    grep -E '^(Uid|Gid|NoNewPrivs|CapEff|Seccomp):' /proc/1/status
```

Confirm the UID/GID values are nonzero, `NoNewPrivs` is `1`, and `CapEff` is
zero. With seccomp filtering enabled, `Seccomp` should be `2`. These checks
verify process settings; also exercise the application under its resource
limits and filesystem permissions.

Create the host directories before starting the container, including the
subdirectories your framework needs. Give the PHP worker's UID/GID write
access to those paths. Install dependencies during the build or deployment,
and refresh generated caches when code changes. If you hit a permissions
error, fix that directory's ownership instead of making the whole app writable.

### Example: Craft CMS writable paths

For Craft, replace the Laravel writable mounts with the paths your site uses:

```yaml
volumes:
  - ./app:/app:ro
  - ./app/storage:/app/storage:rw
  - ./app/config/license.key:/app/config/license.key:rw
  - ./app/web/cpresources:/app/web/cpresources:rw
  - ./app/web/uploads:/app/web/uploads:rw  # Only for a configured local upload directory.
  - ./docker-conf/php-ini:/opt/mode/conf.d:ro
```

Create `./app/config/license.key` as a file before starting the container and
give the worker's UID/GID write access. Craft requires writable storage, its
license key, and generated control-panel resources; local asset paths depend on
the site's filesystem configuration. Keep project
configuration and dependencies read-only in production, and perform updates
through deployment. See [Craft's filesystem requirements](https://craftcms.com/docs/5.x/requirements)
and [storage layout](https://craftcms.com/docs/5.x/system/directory-structure).

### Preserve data, isolate temporary files

Use persistent volumes, host directories, or external storage for uploads and
other durable application data, and back them up. Use `tmpfs` only for data
that can be discarded: its contents disappear when the container stops.
Caches may use temporary storage if the application can recreate them; sessions
need persistent or shared storage if logins must survive restarts or span
replicas. Configure PHP's upload, session, and temporary paths accordingly.
[Docker's tmpfs documentation](https://docs.docker.com/engine/storage/tmpfs/)
describes its lifecycle and memory limits.

If a separate web server serves uploads or generated assets, give it access to
those paths read-only. Prevent PHP/script execution in public upload directories.
Do not treat an operating-system `noexec` mount as a substitute for web-server
rules: PHP can still interpret readable script files.

These examples use the hardened images. Standard and backported FPM images
change PHP configuration and may update user/group IDs at startup. To use a
read-only root filesystem with those images, prepare that configuration and
those identities in a derived image, then start FPM without the startup
changes. Test startup, uploads, sessions, caches, and background jobs in your
own deployment. We haven't included these application examples in the CVE
regression run.

## Reporting a vulnerability

Please report suspected vulnerabilities privately through GitHub Security
Advisories. Avoid including credentials or sensitive system details in public
issues.

## References

- [OWASP's Docker Security Cheat Sheet][owasp-docker] explains the container hardening practices used in our examples.
- Docker documents [daemon settings][docker-daemon], [rootless mode][docker-rootless], [seccomp profiles][docker-seccomp], [resource limits][docker-resources], and [protecting daemon access][docker-socket].

[owasp-docker]: https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html
[docker-daemon]: https://docs.docker.com/reference/cli/dockerd/
[docker-selinux-labels]: https://docs.docker.com/engine/storage/bind-mounts/#configure-the-selinux-label
[docker-rootless]: https://docs.docker.com/engine/security/rootless/
[docker-seccomp]: https://docs.docker.com/engine/security/seccomp/
[docker-resources]: https://docs.docker.com/engine/containers/resource_constraints/
[docker-socket]: https://docs.docker.com/engine/security/protect-access/
[selinux-host]: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_selinux/changing-selinux-states-and-modes_using-selinux
