# Submit and Test

How to test locally and submit to Antithesis.

## Local Testing First

Before submitting to Antithesis, test locally:

- Use `podman compose` if available; fall back to `docker compose`.
- Export a datetime `BUILD_TAG` in the current shell: `export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)`. Both compose files reference `${BUILD_TAG:?...}`, so the same shell session must drive build, `snouty validate`, and `snouty run` — `snouty validate` invokes compose internals that also need the variable resolved.
- Verify that the build compose builds using either `podman compose -f /path/to/antithesis/build/docker-compose.yaml build` or `docker compose -f /path/to/antithesis/build/docker-compose.yaml build`. Use `run_in_background: true` for this command to avoid timeouts.
- Run any language-specific local instrumentation checks described in `references/instrumentation.md`, such as `nm` or `ldd`, before relying on the first Antithesis run to catch packaging mistakes.
- Verify that all built images target `amd64`. For each locally built image, run `podman image inspect "<image>:$BUILD_TAG" --format '{{.Architecture}}'` (or `docker image inspect`) and confirm the output is `amd64`. If any image reports `arm64`, the `platform: linux/amd64` directive is missing or ineffective — fix the build compose before proceeding.
- Use `snouty validate /path/to/config-dir` to ensure that the compose setup can reach setup complete and any configured test-templates work.
- This step is not complete until you can test the deployment locally and prove the harness is ready for workload execution.

## Preparing Submission

- Review all files in the antithesis directory.
- Set `BUILD_TAG` in the shell you will submit from: `export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)`. Both compose files interpolate it, so build and `snouty run` must share a shell session.
- Build images first: `podman compose -f antithesis/build/docker-compose.yaml build` (or `docker compose` if podman is unavailable). The `platform: linux/amd64` directive in each service ensures builds target x86-64 even on ARM hosts. Use `run_in_background: true` for this command to avoid timeouts.
- Snouty handles the rest: it consumes `antithesis/config/`, interpolates env vars (including `BUILD_TAG`), pushes the resolved image tags, and launches the run.

## Environment Setup

- Determine `ANTITHESIS_REPOSITORY` before submission. If it is readable from the current environment, reuse it. Otherwise, ask the user for the registry value.
- Ensure `ANTITHESIS_REPOSITORY` is exported in the environment before running `snouty run`.
- Ensure Docker or Podman is authenticated to the registry.
- For Antithesis-provisioned registries, onboarding covers auth setup.
- For user-owned registries, configure Docker/Podman login manually.
- Ensure the relevant images contain `/opt/antithesis/catalog/` or `/symbols/` exactly as required by the chosen instrumentation path.
- Ensure the SUT image actually contains the Antithesis SDK dependency and the code path containing the bootstrap assertion.

## First Run

```sh
export ANTITHESIS_REPOSITORY=registry.example.com/team/project
export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)

# Build images (use run_in_background: true to avoid timeouts)
podman compose -f antithesis/build/docker-compose.yaml build

# Submit run (same shell, so ${BUILD_TAG} resolves the same way in the runtime compose)
snouty run \
  --webhook basic_test \
  --config antithesis/config \
  --test-name "PROJECT_NAME" \
  --description "first test run" \
  --duration 30
```

Start with a short duration to verify the SUT works. Iterate with the user to fix issues. Document any durable issues or follow-up decisions in the relevant Antithesis scratchbook file under `antithesis/scratchbook/`.

After the first run, review the triage report for:

- `Software was instrumented` in the `Setup` property group
- the bootstrap property emitted by setup, a simple `reachable` check in a startup or readiness path
- any symbolization or instrumentation failures under `No Antithesis session errors`
