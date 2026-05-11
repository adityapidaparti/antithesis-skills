#!/bin/bash
# Emit a blank handoff skeleton to stdout. Pipe to a file and fill in.
# Usage: handoff-skeleton.sh [<finding-slug>] > handoff-<slug>.md
#
# All fields use placeholders <like-this>. Required headings match the
# lint enforced by handoff-lint.sh.

set -euo pipefail

SLUG="${1:-finding-name}"
DATE="$(date -u +%Y-%m-%d)"

cat <<EOF
# Handoff: <one-line bug name> ($SLUG)

Generated $DATE — Antithesis bug-hunt skill.

## Symptom

<one sentence: which property fired, user-visible failure mode>

## Reproduction

- Run name: \`<test-name>\`
- Source tag: \`--source <tag>\`
- Image digests:
  - server: \`sha256:<digest>\`
  - workload: \`sha256:<digest>\`
  - config: \`sha256:<digest>\`
- Fault model: \`<basic_test | basic_k8s_test | ...>\`
- Duration: \`<minutes>\` minutes
- Run report URL: \`<url>\`
- Failing-example timestamps: \`<vt list>\`

## Evidence

### Failing examples

| # | vt | host | thread | signal | si_code |
|---|----|------|--------|--------|---------|
| 1 | <vt> | <host> | <thread> | <sig> | <SI_TKILL or external> |

### Surrounding logs (±5s of failing-example vt)

| Search | Count | First vt | First host |
|--------|-------|----------|------------|
| \`<banner-or-pattern>\` | <n> | <vt> | <host> |

### Fault state at failing-example vt

- <fault description>

### Cluster-mate state at failing-example vt

- <peer host>: <state>

### Backtrace

\`\`\`
<frame> <symbol> <file:line>
...
\`\`\`

(If no backtrace: state "abort path is unlogged; consider \`antithesis-debug\`
 multiverse breakpoint or a SIGABRT pre-handler diagnostic.")

## Hypothesis

<codex-reviewed mechanism statement: what happens during what precondition,
 leading to what assertion violation. Include source file:line citations.>

Source citations:
- \`<file:line>\` — <what>
- \`<file:line>\` — <what>

## Caveats

- <specific source of uncertainty #1>
- <specific source of uncertainty #2>

(Filler caveats not allowed. Each must name a concrete uncertainty.)

## Suggested next step

<concrete action for the receiving team — confirm by inspection, request
 instrumentation, propose fix shape, etc. Do not propose fix code unless
 source access and mechanism are both confirmed.>
EOF
