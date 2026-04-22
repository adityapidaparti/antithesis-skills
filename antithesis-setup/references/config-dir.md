# Config Directory

The `antithesis/config/` directory should include the files Antithesis needs to bring up the system.

## What Goes There

- `docker-compose.yaml`
- Any environment-specific configuration consumed by the services in that compose config

## What Does Not Go There

- Application source code
- Build contexts for SUT images
- Executable test commands or helper scripts
- Dockerfiles
- Build compose files — keep those in `antithesis/build/` so snouty does not ingest build-only inputs

## Submission Flow

When using `snouty run --webhook basic_test --config antithesis/config`:

- Build locally first via `antithesis/build/docker-compose.yaml` so the tags referenced in the runtime compose actually exist. Use the same shell session for build and run so `${BUILD_TAG}` resolves consistently.
- Let Snouty consume the config directory, interpolate environment variables (including `BUILD_TAG`), and launch the run.
