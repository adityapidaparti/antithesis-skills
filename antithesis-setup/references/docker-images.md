# Docker Images

How to create Docker images for the SUT.

## Determine Required Images

Consult the deployment topology from the Antithesis scratchbook, typically `antithesis/scratchbook/deployment-topology.md`, to determine which images are needed.

## Dependencies

Use existing Docker images where possible (e.g., official postgres, minio for S3).

## Services

Find existing Dockerfiles in the project or create new ones. If creating a Dockerfile, put it at `antithesis/Dockerfile` (the canonical path this skill assumes) and use named build stages to split different services. This path is what the build compose templates reference via `dockerfile: antithesis/Dockerfile` with `context: ../..` — i.e. the repo root, reached by going up two levels from `antithesis/build/docker-compose.yaml`. Placing the Dockerfile elsewhere is fine, but keep the `context` pointing at the repo root so the Dockerfile has access to all source.

When you need to write a new Dockerfile, prefer glibc-based base images. Default to the `debian:stable-slim` image unless the project already has a stronger existing convention or a service has a specific runtime requirement that points elsewhere. Avoid introducing Alpine, busybox, or other musl-based images as they can break instrumentation, symbol collection, and debug workflows.

Apply the `references/instrumentation.md` decisions while you adapt images:

- For Java, .NET, JavaScript, and Python flows that rely on Antithesis catalog discovery, add `/opt/antithesis/catalog/` and populate it with the runtime artifacts Antithesis should scan.
- For Go, Rust, C, C++, and similar LLVM-style flows, ensure the final runtime image contains the instrumented artifact and exposes the required symbol files under `/symbols/`.
- Prefer symlinks into `/symbols/` when the original debug files already exist elsewhere in the image and the docs permit it.
- Keep instrumentation-only toolchain changes out of unrelated production image paths when practical by using Antithesis-specific build stages.

### Build Velocity

A typical Antithesis project has one or two heavy, slow-to-build SUT images (instrumented, large dependencies, possibly cross-compiled) and several lightweight helpers (config carriers, workload containers) that change frequently during test authoring. Structure the build so editing a config or a test command does not invalidate the SUT build. Three levers, in order of impact:

**1. Multi-stage Dockerfile ordering.** Put the slow, rarely-invalidated work in early stages, then derive thin stages for each service. A common shape:

```dockerfile
# Heavy, cached. Rebuilds only when deps or SUT source change.
FROM debian:stable-slim AS sut-base
RUN apt-get update && apt-get install -y <deps>
COPY . /src
WORKDIR /src
RUN <instrumented build>

FROM sut-base AS server
# finalize server runtime

# Thin, fast. Rebuilds on every config tweak.
FROM debian:stable-slim AS config
COPY antithesis/config-files /config

# Thin, fast. Rebuilds when test commands change.
FROM debian:stable-slim AS workload
COPY antithesis/workload /workload
```

Each service in `antithesis/build/docker-compose.yaml` picks one of these via `build.target`. Changing a file under `antithesis/config-files/` invalidates the `config` stage only; `sut-base` keeps its cache.

**2. COPY order inside a stage.** Put files you change rarely at the top and files you change often at the bottom. For Go, copy `go.mod`/`go.sum` and run `go mod download` before copying source. For Python, copy `requirements.txt` and `pip install` before copying application code. Each layer's cache invalidates when its own files or any earlier layer changes, so expensive dep-fetch layers stay warm across source edits.

**3. Rebuild one service at a time.** `compose build -f antithesis/build/docker-compose.yaml <service>` rebuilds just that service, reusing the cache for everything else. During workload iteration this usually means `compose build foobar-workload` finishes in seconds. Only rebuild the full set when you change the SUT or its dependencies.

### Image Naming

Image names must include a prefix derived from the SUT's project name so that images are immediately identifiable. For example, if the project is called `foobar`:

- `foobar-server`
- `foobar-workload`
- `foobar-config`

Do not use generic names like `server`, `workload`, or `config` without the project prefix.

Tag locally-built images with a UTC datetime, not `:latest`. Use `${BUILD_TAG}` interpolation in both compose files (see below) and set `BUILD_TAG` in the shell before building:

```sh
export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)
```

`:latest` silently pins to whatever was tagged last, which makes it easy to submit a run against stale images without realizing. A datetime tag makes build provenance visible in triage.

Prefer `${BUILD_TAG:?...}` over bare `${BUILD_TAG}` in compose files. The `:?` suffix makes compose error out with a readable message if `BUILD_TAG` is not set — which catches the common failure mode of opening a new shell between build and run.

## Build vs Runtime Compose

The skill splits build and runtime concerns across two compose files:

- `antithesis/build/docker-compose.yaml` — build spec. Each locally-built SUT service has both `build:` (context, dockerfile, target) and `image:` (project-prefixed, `${BUILD_TAG}`-tagged). Public images do not appear here. The top-level `name:` is optional here; it affects only local compose project scoping and does not propagate to the runtime or snouty.
- `antithesis/config/docker-compose.yaml` — runtime spec consumed by snouty. Every service uses `image:` only. Local services reference the same `${BUILD_TAG}` tag the build compose produced.

Every service in both files must include `platform: linux/amd64` — Antithesis runs on x86-64, and ARM hosts (e.g. macOS Apple Silicon) will otherwise build or pull the wrong architecture.

Build compose example:

```yaml
# antithesis/build/docker-compose.yaml
services:
  server:
    platform: linux/amd64
    build:
      context: ../..
      dockerfile: antithesis/Dockerfile
      target: server
    image: foobar-server:${BUILD_TAG:?set BUILD_TAG before compose build (export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ))}
```

Matching runtime reference:

```yaml
# antithesis/config/docker-compose.yaml
services:
  server:
    container_name: foobar-server
    hostname: foobar-server
    platform: linux/amd64
    image: foobar-server:${BUILD_TAG:?set BUILD_TAG before compose build (export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ))}
    init: true
```

The `image:` tag must be identical across the two files for each local service, service-for-service. Because both files use `${BUILD_TAG:?...}`, enforcement reduces to "don't hardcode a tag on one side." `compose build`, `snouty validate`, and `snouty run` must all happen in the same shell session so the interpolation matches.

## Clients

If the deployment includes a client or workload image, make sure it can later receive test templates at `/opt/antithesis/test/v1/`. The `antithesis-setup` skill does not need to create real test templates; it only needs to preserve the path and image structure that `antithesis-workload` will use. If helper files later live inside a template, prefix their file or directory names with `helper_` so Antithesis ignores them.

## Disable Color Output

Antithesis collects and stores raw bytes from container output. ANSI escape codes (colors, cursor movement, etc.) are not rendered and appear as garbage in logs and triage output. **Disable color output in every image Antithesis runs.**

Prefer baking this into the image via the Dockerfile so it is present regardless of how the container is invoked:

```dockerfile
ENV NO_COLOR=1
```

The runtime compose (`antithesis/config/docker-compose.yaml`) may also set `NO_COLOR: "1"` in `environment:` as a belt-and-suspenders measure. The build compose does not need to set `NO_COLOR` in any `environment:` block, because its services are never run as containers — they exist only to build images.

`NO_COLOR` is a widely adopted convention (see https://no-color.org/) honored by most CLI tools, test frameworks, and language runtimes.

Additionally, if the SUT or its dependencies have their own color flags (e.g. `--no-color`, `FORCE_COLOR=0`, `GCC_COLORS=`, `PYTEST_ADDOPTS=--no-header -p no:color`), disable those too. The goal is zero ANSI escape sequences in any container output.

## Requirements

- All images must target Linux x86-64. Set `platform: linux/amd64` on every service in both the build compose and the runtime compose (public images like postgres will also pull the wrong architecture on ARM hosts without it).
- All images must disable color/ANSI output at runtime. Set `NO_COLOR=1` via `ENV` in the Dockerfile, or via `environment:` in the runtime compose (not the build compose).
- Follow the Docker best practices guide: `https://antithesis.com/docs/best_practices/docker_best_practices/`
