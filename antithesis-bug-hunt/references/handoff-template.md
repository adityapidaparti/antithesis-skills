# Handoff package template

Step 5a output — the markdown ticket-ready package handed to the SUT team. Use the `assets/handoff-skeleton.sh` script to generate a blank skeleton; fill in from the Step 3 evidence package and Step 4 hypothesis.

## Required headings (lint enforced)

The handoff doc MUST contain these top-level sections in this order:

1. `## Symptom`
2. `## Reproduction`
3. `## Evidence`
4. `## Hypothesis`
5. `## Caveats`
6. `## Suggested next step`

Use `assets/handoff-lint.sh <path-to-handoff.md>` to verify before filing. The lint exits non-zero if any required heading is missing.

## Section guidance

### Symptom

One sentence. Names the property that fired and the user-visible failure mode (crash, hang, wrong answer, slow). No mechanism speculation here.

> Example: "comdb2 watchdog_thread aborts via SIGABRT under network fault injection during long-running queries."

### Reproduction

Concrete configuration that reproduces. The SUT team needs to be able to recreate the scenario.

- Run name: `<test-name>`
- Source tag: `--source <tag>`
- Image digests:
  - server: `sha256:<digest>`
  - workload: `sha256:<digest>`
  - config: `sha256:<digest>`
- Fault model / webhook: `<basic_test | basic_k8s_test | ...>`
- Duration: `<minutes>`
- Run report URL: `<url>`
- Failing-example timestamps: `<vt list>`

### Evidence

Direct copy of the Step 3 evidence package. Includes:
- Failing-example envelope table
- Surrounding-logs table (with explicit "no logged abort path" note if applicable)
- Fault state at vt
- Cluster-mate state
- Backtrace if available, OR explicit "no backtrace; consider instrumentation"

Verbatim log quotes are valuable — include them with `vt host` prefix:

```
115.599 m5 __SIGABRT_PREHANDLER_FIRED__ thread=watchdog_thread si_code=-6(SI_TKILL)
```

### Hypothesis

Codex-reviewed hypothesis (Step 4). Format:

> "The finding fires because [mechanism] happens during [precondition] while [state]. This causes [direct consequence], which trips [contract / assertion / invariant]."

Include the specific source-line citations if known (file:line). If the hypothesis was uncertain, name the uncertainty:

> "The hypothesis is consistent with backtrace and surrounding logs but has not been confirmed by a control run. Confirmation would require [specific test]."

### Caveats

Each caveat names a specific source of uncertainty. Examples:

- "The abort path is unlogged; the backtrace is the only evidence connecting this to `string_ref` semantics."
- "The hypothesis assumes the abort thread name maps cleanly to the calling site — if signal delivery routed to a different thread the attribution flips."
- "Evidence is from one Antithesis run; we did not rerun to test reproducibility."
- "Schedule-volatility check passed (last 5 runs) but the SUT image has not been pinned long enough for full confidence."

Filler caveats ("there's some uncertainty here") are not allowed. If the lint fails the caveats section because they don't have a specific source, expand them.

### Suggested next step

Concrete action for the receiving team. Examples:

- "Confirm by inspecting `<file:line>` and the lock-acquisition discipline around `<field>`. If a fix is straightforward, propose a 1-commit diff and we can A/B verify."
- "If a fix is not straightforward, recommend installing a SIGABRT pre-handler diagnostic per `<reference link>` and rerunning to capture the actual abort site."
- "Workload-induced — recommend reviewing the property's threshold."

Do not propose a fix in this section unless source access is confirmed and the mechanism is well-understood. The handoff is for the SUT team to author the fix.

## Anti-patterns to avoid in handoffs

- "We found a major bug." Lead with the symptom, not the framing.
- "Antithesis surfaced this." Mention the discovery vector once at most. The SUT team cares about the bug, not the discovery story.
- Mixing hypothesis with evidence. Evidence is what the run shows; hypothesis is what you think it means. Keep separate.
- Claiming the fix is simple before the team has agreed on the diagnosis.

## Length

Aim for ≤500 words plus tables. Long handoffs get skimmed. The Evidence section can be longer if it's tabular; prose should stay tight.
