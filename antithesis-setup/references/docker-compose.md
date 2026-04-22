# Docker Compose

How to write the docker-compose.yaml.

## Goal

Create a working Docker Compose config at `antithesis/config/docker-compose.yaml`.

## Project Name

The runtime compose **must** set the top-level `name:` to the SUT's project name. This controls the Compose project name and auto-prefixes service containers, networks, and volumes. For example, for a project called `foobar`:

```yaml
name: foobar
```

The build compose's top-level `name:` is optional and purely for local compose project scoping — it does not propagate to snouty or to the runtime.

## Service Keys

Use the short, unprefixed form as the service key (e.g. `server`, not `foobar-server`). The `container_name:` and `hostname:` carry the project prefix; the service key does not need to repeat it. Service keys should match between the build compose and the runtime compose for each local service so the correspondence is obvious.

## Container Name and Hostname

Every service must set both `container_name:` and `hostname:` to the same value. Antithesis sometimes uses `hostname` rather than `container_name` in its log messages, so making sure they are the same eliminates ambiguity during log analysis. Without `container_name`, Antithesis falls back to auto-generated names like `antithesis-<service>-<number>`, which makes triage harder.

Do not use underscores in `hostname` or `container_name` — underscores are not valid DNS label characters. Use hyphens (e.g. `foobar-server`, not `foobar_server`).

## Image References

This file is runtime-only. Every service uses `image:` to reference an already-built image. **No `build:` directives here** — building is handled by the separate `antithesis/build/docker-compose.yaml` (see `references/docker-images.md`).

- **Local SUT images** use `image:` with a project-prefixed name and a `${BUILD_TAG}` datetime tag (e.g. `foobar-server:${BUILD_TAG}`). The same `${BUILD_TAG}` must appear in `antithesis/build/docker-compose.yaml` so the tag built is the tag run.
- **Public images** use `image:` directly, pinned to an upstream version (e.g. `docker.io/library/postgres:17.2`).

Do **not** use `:latest` for locally-built images. `:latest` silently pins to whatever was tagged last and makes it easy to run against stale bits; a datetime tag makes provenance obvious in triage.

Every service must include `platform: linux/amd64` because Antithesis runs on x86-64. This applies to both local and public images — without it, pulls on ARM hosts (e.g. macOS Apple Silicon) will produce the wrong architecture.

Write `${BUILD_TAG}` with a `:?` guard so compose fails loudly if the variable is unset instead of resolving to an empty string and silently falling back to `:latest` or a malformed tag.

Example:

```yaml
name: foobar

services:
  server:
    container_name: foobar-server
    hostname: foobar-server
    platform: linux/amd64
    image: foobar-server:${BUILD_TAG:?set BUILD_TAG before compose build (export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ))}
    init: true

  postgres:
    container_name: foobar-postgres
    hostname: foobar-postgres
    platform: linux/amd64
    image: docker.io/library/postgres:17.2
    init: true
```

`${BUILD_TAG}` is a shell variable set before `compose build` (e.g. `export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)`). Both the build compose and the runtime compose interpolate it, so `compose build`, `snouty validate`, and `snouty run` must all happen in the same shell session. See `references/submit-and-test.md` for the full sequence.

## Podman Compose Compatibility

Antithesis uses `podman compose` behind the scenes. For compatibility, prefer `podman compose` over `docker compose` when testing locally. Use `podman compose` if available; otherwise fall back to `docker compose`.

## Hermetic Execution

The Antithesis environment has no internet access, so every image referenced here must already exist — either pre-built via `antithesis/build/docker-compose.yaml` and pushed, or available in the Antithesis registry. This is the operational reason the runtime compose carries no `build:` directives: `compose build` inside Antithesis would have no way to fetch base images or source.

## Service Orchestration

Use `depends_on` with healthchecks to order startup. A service that depends on another should wait for that dependency to report healthy before starting, not just "started":

```yaml
services:
  postgres:
    image: docker.io/library/postgres:17.2
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 2s
      timeout: 2s
      retries: 30

  server:
    image: foobar-server:${BUILD_TAG:?set BUILD_TAG}
    depends_on:
      postgres:
        condition: service_healthy
```

Without healthchecks, `depends_on` only waits for the container to start, which rarely means the service inside it is ready to accept work.

## Init Process

Set `init: true` on every service. This runs a tiny init process as pid 1 and re-parents the service's own process so it does not run as pid 1. Antithesis cannot collect core dumps from a pid 1 process, so without `init: true` any crash evidence is lost.

## Things to Avoid

The Antithesis Docker best practices (<https://antithesis.com/docs/best_practices/docker_best_practices/>) explicitly call out a few anti-patterns. Do not:

- Set a custom `logging:` driver. Antithesis collects stdout/stderr directly; a custom driver will still generate logs but they will not appear in debugging artifacts.
- Configure `internal: true` on any network. That isolates the service from the Antithesis network and breaks connectivity.
- Set `pull_policy:`. Antithesis pulls images before bringing the system up; a pull policy that tries to reach the internet at run time will fail because there is no internet access.
- Rely on `compose build` inside Antithesis. Building happens locally beforehand; see `references/docker-images.md`.

## setup_complete Signal

Ensure at least one entrypoint emits the `setup_complete` event. Use `antithesis/setup-complete.sh` or call the SDK's setup complete method. Only emit once the system is healthy and ready for testing. Do not emit `setup_complete` from `antithesis/test/` or from any `first_` command; those commands do not start until after Antithesis has already observed `setup_complete`.

## Named Volumes

If you need reliable communication between containers, mount a named volume to every container. Useful for sharing configuration files.

## Test Template Mounting

Ensure the test directory path will be available at `/opt/antithesis/test/v1/` in the appropriate container(s) once workload code is added. This skill only needs to wire the environment so later workload templates can run there; defining those templates belongs to `antithesis-workload`.
