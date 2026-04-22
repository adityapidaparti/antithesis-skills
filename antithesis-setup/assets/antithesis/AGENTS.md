This directory contains files relevant to running tests in Antithesis.

Use the `antithesis-setup` skill to scaffold and manage this directory. Use the `antithesis-research` skill to analyze the system and build a property catalog. Use the `antithesis-workload` skill to implement assertions and test commands. Use the `antithesis-launch` skill to build, validate, and submit Antithesis runs — do not run `snouty run` directly.

**snouty run**
Use `snouty run --webhook basic_test --config antithesis/config` to start an Antithesis run. Always build from `antithesis/build/docker-compose.yaml` first (`compose build -f antithesis/build/docker-compose.yaml`) in the same shell session, with `BUILD_TAG` exported, so the tags referenced by `antithesis/config/docker-compose.yaml` resolve to freshly-built images.

**snouty validate**
Use this command to quickly validate changes to the Antithesis scaffolding. See `snouty validate --help` for details.

**setup-complete.sh**
Inject this script into a Dockerfile to notify Antithesis that setup is complete. This script should only run once the system under test is ready for testing. Antithesis will not run any test commands until it receives this event.

**build**
This directory contains `docker-compose.yaml` — the build spec for local SUT images. Each service here has both `build:` and `image:` (tagged with `${BUILD_TAG}`). Public images do not appear here. Run `compose build -f antithesis/build/docker-compose.yaml` before submitting.

**config**
This directory contains the runtime `docker-compose.yaml` used to bring up this system within the Antithesis environment, along with any closely related config files. Services here use `image:` only — no `build:` directives. Snouty will push the tagged images, consume this config directory, and launch the run.

**scratchbook**
This directory is the Antithesis scratchbook for the codebase. It contains documents such as system analysis, property catalogs, topology plans, per-property evidence files (in `scratchbook/properties/`), property relationship maps, and other persistent integration notes. Keep it up to date as Antithesis-related decisions change.

**test**
This directory contains test templates. A test template is a directory containing test command executable files. Each test command must have a valid prefix: `parallel_driver_, singleton_driver_, serial_driver_, first_, eventually_, finally_, anytime_`. Prefixes constrain when and how commands are composed in a single timeline. Files or subdirectories prefixed with `helper_` are ignored by Antithesis and can be used for helper scripts kept alongside the commands.
