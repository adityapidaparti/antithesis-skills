---
name: antithesis-bug-hunt
description: >
  Orchestrate "find and characterize a bug from a completed Antithesis run."
  Takes a run report URL or id, walks attribution → evidence → codex-reviewed
  hypothesis → handoff package OR (with SUT source access) fix + verification.
  Calls antithesis-triage, antithesis-query-logs, antithesis-debug,
  antithesis-launch, and the codex:rescue subagent. Use when the user says
  "find a bug", "investigate this run", "what's actually broken", "drill
  into this finding", or hands you a report URL with no further direction.
  Distinct from antithesis-triage, which inspects a single run's panel
  without orchestrating attribution / hypothesis / handoff.
compatibility: Requires snouty (https://github.com/antithesishq/snouty), agent-browser (https://github.com/vercel-labs/agent-browser), jq, and the codex:rescue subagent (https://github.com/openai/codex). Inherits prerequisites from antithesis-triage and antithesis-launch.
metadata:
  version: "2026-05-09 v3"
---

# antithesis-bug-hunt

End-to-end orchestrator for Antithesis bug discovery. Designed for the
common customer case (SUT binary, can't easily rebuild, need to triage
and hand off) with an "advanced" branch for the rare source-access case
(diagnostic patch, A/B verification).

**Reference files:** This skill's `references/` directory contains
detailed guides for specific steps. Do NOT read them up front — only
when a workflow step explicitly tells you to. Each reference file is
mentioned by name at the point where it is needed.

## Prerequisites

This skill orchestrates `antithesis-triage`, `antithesis-query-logs`,
`antithesis-debug`, `antithesis-launch`, and the `codex:rescue` subagent.
The tool gates from those skills apply here — fail fast at skill entry
instead of waiting for a sub-skill to fail mid-workflow.

- DO NOT PROCEED if `snouty` is not installed. See `https://raw.githubusercontent.com/antithesishq/snouty/refs/heads/main/README.md`.
- DO NOT PROCEED if `agent-browser` is not installed. See `https://raw.githubusercontent.com/vercel-labs/agent-browser/refs/heads/main/README.md`.
- DO NOT PROCEED if `agent-browser` is older than `v0.23.4`. Upgrade with `agent-browser upgrade`.
- DO NOT PROCEED if `jq` is not installed. See `https://jqlang.org/download/`.
- DO NOT PROCEED if the `codex:rescue` subagent is not available (Step 4 review is mandatory). Verify with `codex:setup`.

### Authentication

Browser SSO auth is **not** gated at skill entry. It is checked
transitively at Step 1 when `antithesis-triage` navigates to the
report URL — if the SSO cookie has expired, triage's navigation
redirects to Google sign-in and surfaces the failure. At that point
follow `antithesis-triage`'s `references/setup-auth.md` to refresh.

If you know the cookie is stale before starting (e.g., it has been
> 8 hours since the last triage session), refresh it first to avoid
re-running Step 1.

## When to invoke

- User hands you a completed run URL or run id with no further direction.
- User says "find a bug," "investigate," "what's broken," "drill into this."
- User asks you to demonstrate Antithesis on a new SUT.

## When NOT to invoke

- User wants a full evaluation from scratch (workload design + topology +
  property catalog) — that's `antithesis-research` then `antithesis-workload`.
- User wants to launch a run — that's `antithesis-launch`.
- User wants to read one specific finding's report panel — that's
  `antithesis-triage` directly.

## Required input

- A run identifier: report URL, run name, or session id. Without one,
  ask the user; do not invent.
- Source tag (`--source` value at submit) if available. Used for
  cross-run history lookup. Optional but valuable.

## Optional input

- "SUT source access? yes/no" — toggles advanced branches (Step 5b
  diagnostic patch, Step 5c fix-and-verify). Default: no. If unset and
  the workflow needs it, ask once and remember.

## Procedure

This is a state machine with explicit gates. Do not skip steps. Each
step's output is input to the next.

### Step 1: Triage the run

Use `antithesis-triage`. Antithesis's runs page assigns each finding to one
of four buckets via `findingsMap` parsing: `new`, `ongoing`, `resolved`,
`rare`. (Note lowercase — these are the parser tokens.) Property-level
status from `containerStatus` is one of `passed | failed | unfound | unknown`.

- Pull `new` and `ongoing` finding names + failing-example timestamps + host
  attribution.
- `resolved` findings are not load-bearing for this step — they fired in
  prior runs but not this one. Flag if any were claimed-as-fixed without
  an A/B; otherwise ignore.
- `rare` is "fired in <N timelines"; treat as `new` for attribution
  purposes (rare ≠ noise — Antithesis flagged it because the witnessing
  rate was low across timelines).
- Note platform-noise findings (`Logging output was limited`, etc.) and
  exclude them from further work.

Output: structured list of real findings to consider.

### Step 2: Sort findings by attribution priority

**This is the most important step and the one most agents skip.** Skipping
it leads to speculative-fix loops against schedule-volatile findings that
don't represent real bugs.

Read `references/attribution.md`. Apply the 4-bucket rubric (real-novel /
real-persistent / schedule-volatile / workload-induced) to each finding.

**Gate**: if the top finding is schedule-volatile, stop and report
"reproduce-or-suppress" recommendation. Do not proceed to Step 3 for
schedule-volatile findings.

### Step 3: Collect evidence for the top real finding

Read `references/evidence-package.md`. Walk the checklist: failing-example
envelope, surrounding logs (call `antithesis-query-logs`), fault state,
cluster-mate state, backtrace if available.

If the abort path is unlogged (zero hits across the standard log queries),
explicitly note it in the evidence package — that's the trigger for
considering a diagnostic patch in Step 5b.

### Step 4: Form a hypothesis with codex review

Even if the evidence seems clear:

1. Draft a hypothesis: "The finding fires because X happens during Y
   while Z is in state W."
2. Use `codex:rescue` to red-team the hypothesis. Specifically ask:
   - Is the hypothesis source-verifiable from the cited line numbers?
   - What's the simplest counter-example?
   - What evidence would refute it?
   - Are there sibling findings the same hypothesis should also explain
     (or explicitly should not)?
3. Iterate the hypothesis based on codex's response, OR mark it as
   "evidence insufficient — needs additional instrumentation" and route
   to Step 5b.

**Do not skip codex review.** This is load-bearing for catching overstated
claims, missing edge cases, and absolutist framing.

### Step 5: Decide the path forward

Three exits, the agent picks one based on input flags and evidence.

#### Step 5a: Handoff (default for binary-only customers)

The default for any customer who can't easily modify SUT source. Read
`references/handoff-template.md` for required sections, then generate
the skeleton with `assets/handoff-skeleton.sh` and fill it from the
Step 3 evidence + Step 4 hypothesis.

After filling: run `assets/handoff-lint.sh <path>` to check required
sections + quality rules. Iterate until lint passes.

Save the handoff to the user's local triage scratchbook (path varies
per repo — check `antithesis/scratchbook/triage/` first, fall back to
`~/triage/`). Filename: `handoff-<finding-slug>.md`.

#### Step 5b: Diagnostic patch (advanced, source access required)

Trigger conditions:
- Step 3 flagged "abort path is unlogged" (zero hits across all standard log queries).
- AND user has SUT source access AND can rebuild + redeploy.
- AND `antithesis-debug` (multiverse debugger) cannot reach the abort
  moment cleanly.

**Try `antithesis-debug` FIRST.** If you can capture a backtrace at the
abort site without modifying SUT source, do it that way. Diagnostic
patches are a fallback when the debugger can't reach the moment (e.g.,
signal-handler context, very early boot).

If you do need a patch, read `references/diagnostic-patches.md` for
templates and discipline rules. Get explicit user confirmation before
authoring instrumentation.

After the diagnostic-patch run completes, return to Step 3 with the new
evidence.

#### Step 5c: Fix + verify (advanced, source access required)

If hypothesis is well-formed and a small fix is obvious:

1. Author the fix.
2. Have `codex:rescue` audit it for necessity-and-sufficiency.
3. Read `references/verification.md` for the rerun-discipline OR A/B
   procedure. Pick one based on rigor needs.
4. **Do not** claim the fix verified on a single post-fix run going
   silent. Schedule-coincidence is a real risk; verification requires
   either persistence-of-silence across multiple reruns OR an explicit
   A/B with a control that reproduces the bug.

## Output

A structured markdown report covering:

- TL;DR (3 lines): which finding investigated, attribution verdict,
  next step.
- Evidence package (Step 3 output).
- Hypothesis + codex review summary (Step 4).
- Action taken (Step 5 path) and result.

For binary-only customers: a handoff doc ready to file as a ticket.
For source-access customers with a verified fix: a diff + run links.

## Anti-patterns

Default OFF behaviors:

- **Iterate fixes against a finding without first classifying its
  attribution.** Step 2 is mandatory.
- **Treat "RESOLVED in next run" as a fix.** Use rerun-discipline or
  A/B explicitly; do not infer.
- **Skip codex review on hypotheses.** Step 4 is mandatory.
- **Conflate property-family members.** `bank.sum_balances...`,
  `bank.read_only.sum_balances...`, `bank.anytime.sum_balances...` are
  distinct findings even if their names share a prefix.
- **Add caveats that protect Claude rather than inform the user.** Each
  caveat names a specific source of uncertainty. The handoff lint
  enforces this.
- **Self-congratulatory narrative** in handoff docs or fix writeups.
  Lead with mechanism, not process. The handoff lint catches common
  framings.
- **More than 2-3 speculative iterations on the same finding.** After
  three rounds without closure, pivot to instrumentation (Step 5b) or
  reconsider Step 2 classification.

## Skills it depends on

- `antithesis-triage` — Step 1, Step 2 history lookup, Step 5a handoff
- `antithesis-query-logs` — Step 3 surrounding-log search
- `antithesis-debug` — Step 5b alternative to patch
- `antithesis-launch` — Step 5c verification runs
- `codex:rescue` — Step 4 hypothesis review, Step 5c fix audit

## Calibration

Authored after a comdb2 evaluation that found and verified a real
string_ref UAF in upstream Bloomberg comdb2. The load-bearing patterns
this skill codifies, in order of impact:

1. Pivot to instrumentation after 2-3 speculative fix iterations — Step 5b.
2. Codex review of every hypothesis and writeup — Step 4.
3. Explicit verification with control + variant comparison or
   identical-config rerun-discipline — Step 5c.
4. Distinguishing real findings from schedule-coincidence — Step 2.

## Anti-calibration

This skill assumes a single SUT and a stable workload. It does not help
with:

- Workload bugs (assertion is wrong, threshold is too tight) — flag
  in Step 2 classification, hand to `antithesis-workload`.
- Topology bugs (cluster doesn't form, setup_complete never fires) —
  hand to `antithesis-setup`.
- Antithesis platform issues (run marked Incomplete, no logs indexed)
  — hand to `antithesis-skills-feedback`.

If any of these surface during the bug hunt, exit the skill and route
to the appropriate sibling.

## Self-Review

Before declaring this skill complete on an investigation, check:

- Step 2 attribution buckets were applied to every NEW finding, not
  just the one chosen.
- Step 3 evidence package contains all required fields (envelope,
  surrounding logs, fault state, cluster-mate state, backtrace or
  explicit absence).
- Step 4 hypothesis was reviewed by codex; the hypothesis cites at
  least one source line and names what would refute it.
- Output (handoff or fix-verification writeup) passes the relevant
  lint (`assets/handoff-lint.sh` for handoffs).
- No filler caveats. Each named caveat has a concrete uncertainty.
- No self-congratulatory framing. Mechanism-first.
- For verification claims: identical-config rerun-discipline OR A/B
  was used, not a single post-fix silent run.
