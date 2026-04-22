---
name: antithesis-launch
description: >
  Launch an Antithesis run with snouty by discovering the harness layout,
  building the right Docker Compose config, running `snouty validate`,
  bailing on validation failure, and then submitting `snouty run` with sane
  metadata. Use when the user wants to send, submit, or launch an Antithesis
  run. This skill takes duration in minutes as input.
compatibility: Requires docker (or podman) with compose and snouty (https://github.com/antithesishq/snouty).
metadata:
  version: "2026-04-20 bc08fb6"
---

# Antithesis Launch

## Prerequisites

- DO NOT PROCEED if `snouty` is not installed. See `https://raw.githubusercontent.com/antithesishq/snouty/refs/heads/main/README.md` for installation options.

## Goal

Launch an Antithesis run in this order only:

1. export `BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)` — datetime tag shared by the build and runtime compose files
2. `docker compose -f <harness>/build/docker-compose.yaml build`
3. `snouty validate <harness>/config`
4. if validation fails, stop and report the error
5. `snouty run` — in the same shell so `${BUILD_TAG}` resolves consistently

## Required Input

- `duration` in minutes is required. If the user did not provide it, ask before submitting the run.

## Discovery

- Start from any user-provided path, command, or Antithesis directory name.
- Otherwise, inspect the repo to understand how the harness is wired. Check nearby `AGENTS.md`, `README*`, `Makefile*`, and Antithesis-specific scripts before choosing commands.
- Find the **runtime** compose by locating the `docker-compose.yaml` intended for Antithesis — the one snouty consumes. Prefer directories like `antithesis/config`, but support non-standard layouts.
- Find the **build** compose by looking for a sibling `build/docker-compose.yaml` (typical layout: `antithesis/build/docker-compose.yaml` alongside `antithesis/config/docker-compose.yaml`). If only a combined compose exists (older harness that still has `build:` directives in the config compose), use the config compose for the build step and warn the user that the harness predates the build/runtime split.
- Treat these as strong Antithesis signals: nearby `scratchbook/` or `test/` directories, compose content mentioning `/opt/antithesis`, `ANTITHESIS_` env vars, `setup_complete`, or existing `snouty` examples.
- If multiple compose files look plausible, prefer the ones referenced by repo docs or existing `snouty run` examples. If the choice is still ambiguous, ask the user instead of guessing.
- Use the directory containing the runtime compose as the `snouty validate <CONFIG>` and `snouty run --config <CONFIG>` argument.
- Build against the build compose with `docker compose -f <BUILD_COMPOSE> build`. If `docker compose` is unavailable, fall back to `docker-compose -f ... build`.
- Export `BUILD_TAG` in the same shell before the build and keep it exported through `snouty run` — both compose files interpolate it.

## Run Arguments

- Determine the webhook in this order: explicit user input, existing repo docs/scripts/examples, otherwise default to `basic_test`.
- `snouty run --config` requires `ANTITHESIS_REPOSITORY`. Reuse the current environment if it is already set. If not, stop and ask the user for it.
- Always set all of these explicitly:
  - `--duration`: the user-provided duration
  - `--source`: repo name
  - `--test-name`: repo name plus branch or config name
  - `--description`: short, readable description of the run, including details such as the branch name, currently goal, or what you changed since the last run.

## Execution

- These commands can take a long time. Prefer background execution or generous timeouts instead of assuming quick completion.
- Do not run `snouty run` unless the build succeeded and `snouty validate` exited successfully.

```sh
export BUILD_TAG=$(date -u +%Y%m%dT%H%M%SZ)
docker compose -f "$BUILD_COMPOSE" build
snouty validate "$CONFIG_DIR"
snouty run \
  --webhook "$WEBHOOK" \
  --config "$CONFIG_DIR" \
  --duration "$DURATION" \
  --source "$SOURCE" \
  --test-name "$TEST_NAME" \
  --description "$DESCRIPTION"
```

`$BUILD_COMPOSE` is typically `$CONFIG_DIR/../build/docker-compose.yaml`. For older harnesses without a separate build compose, `$BUILD_COMPOSE` may equal `$CONFIG_DIR/docker-compose.yaml`.

## Output

- Report the config directory, compose build command, validate command, and final `snouty run` command shape before submission.
- If validation fails, stop immediately and show the failing command plus the key error.

## Self-Review

- The chosen config directory is the one that actually contains the Antithesis runtime `docker-compose.yaml` (the one snouty consumes).
- The build step used the build compose (`antithesis/build/docker-compose.yaml` in the standard layout), not the runtime compose.
- `BUILD_TAG` was exported before build and remained exported through `snouty run`, so both compose files interpolate the same datetime tag.
- Validate and run both target the runtime config directory.
- `snouty validate` succeeded before `snouty run` was invoked.
- The run set `source`, `test-name`, `description`, and `duration` explicitly.
- Missing blockers such as `duration`, `ANTITHESIS_REPOSITORY`, or an ambiguous config location caused a stop instead of a bad submission.
