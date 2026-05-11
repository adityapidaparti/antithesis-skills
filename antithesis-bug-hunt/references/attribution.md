# Finding attribution — the 4-bucket rubric

This is **Step 2** of the bug-hunt skill. It is mandatory and gates everything downstream. A finding's bucket determines whether it deserves a fix attempt or should be suppressed.

## Status terminology

Antithesis's runs page bucketizes each run's findings into `new`, `ongoing`, `resolved`, `rare` (lowercase as parsed by `findingsMap` in the antithesis-triage runtime). This file uses those tokens.

Per-property status (separate concept) is `passed | failed | unfound | unknown` from `containerStatus`. This file refers to the run-bucket tokens unless noted.

## The four buckets

### Real-novel (HIGH priority)

The finding appears in this run's `new` (or `rare`) list AND has not appeared in any prior run with the same source tag. Treat as a likely new bug.

Required check before classifying as real-novel:
- Pull the last K runs of the same `--source` tag (or last K runs of the SUT image if no source tag). See "Choosing K" below.
- Confirm the finding name is absent from each one's `new` + `ongoing` lists.
- If history is unavailable, follow the no-history fallback below.

### Real-persistent (MEDIUM priority)

The finding appears in `new` or `ongoing` and has appeared in ≥3 prior runs without ever flickering to silent. Treat as a known bug — it may already be in someone's queue. Surface it but do not duplicate effort. Check whether the SUT team has an existing handoff for it before proceeding.

### Schedule-volatile (SUPPRESS)

The finding has toggled `new` ↔ silent across ≥2 prior runs *without related code changes between them*. The Antithesis scheduler explored a triggering schedule in some runs and not others.

**Do not ship fixes against schedule-volatile findings.** The "next run is silent" signal you'd use to claim verification is what created the volatility classification — you can't trust it. The right call is one of:

- **Reproduce-or-suppress**: rerun the same image M times of identical fault model + duration. See "Choosing M" below. If it fires in ≥1 of M, classify as real and proceed. If silent in all M, classify as workload-induced or suppress entirely.
- **Workload investigation**: if the finding's witnessing code has thresholds or tolerances that depend on schedule, the workload is overpunishing. Hand to `antithesis-workload`.

Example: comdb2 `bank.anytime.sum_balances_equals_initial_total` flickered `new` → silent → `new` → silent across 5 runs (fixv1, fixv2, fixv3a, fixv4a, fixv4b) without related code changes. Was attributed (incorrectly) as "fixed" in fixv2 and fixv3a, regressed in fixv4a. Real cause was a different bug entirely.

### Workload-induced (WORKLOAD-FIX, not SUT-FIX)

The finding fires consistently but the assertion threshold, property design, or driver logic is wrong. Common shapes:

- An `Always` property that fires because the workload reads from a host the fault model just paused. The SUT is fine; the workload's read-side timeout is too short.
- An `Always` property whose invariant is incorrect (e.g., expects an exact-row-count when concurrent transfers can leave a different distribution).
- A `Sometimes` marker that never fires because the driver schedule never reaches the witnessing path.

Hand these to `antithesis-workload` for property revision. Do not file as SUT bugs.

## Classification procedure

For each finding in the run's `new` (or `rare`) list:

1. Extract the property name (precise — `bank.anytime.sum_balances_equals_initial_total` is distinct from `bank.read_only.sum_balances_equals_initial_total`).
2. Pull last K runs of the same source tag using `antithesis-triage`'s recent-runs view (filter by source). If no source tag exists, fall through to the no-history path.
3. For each prior run, check whether the property name appears in `new`, `ongoing`, or `resolved`.
4. Tally the history:
   - 0 prior `new`/`ongoing` appearances → real-novel candidate
   - ≥3 prior `new`/`ongoing` appearances, no silent runs interspersed → real-persistent
   - Any `new` ↔ silent ↔ `new` toggle → schedule-volatile
   - All appearances track workload or fault config changes → workload-induced
5. If multiple buckets fit, pick the most conservative (schedule-volatile > workload-induced > real-novel > real-persistent in terms of "do nothing" caution).

## Choosing K and M

These are calibration knobs; tighter is more rigorous, looser is cheaper:

| Knob | Default | Lower (cheap) | Higher (rigorous) | Trade-off |
|---|---|---|---|---|
| K (history depth) | 5 prior runs | 3 | 10 | Lower K may miss old volatility patterns; higher K asks the runs page for more data |
| M (rerun count) | 3 | 2 | 5 | Lower M lets schedule-coincidence slip through; higher M costs more compute |

Defaults are calibrated for "cadence ≈ daily Antithesis runs" — K=5 covers ~1 week of history, M=3 explores ~3 distinct schedule seeds. Adjust if the customer runs more or less frequently. Document the K and M used in the handoff so a reviewer can recalibrate.

## No-history fallback

When history is genuinely unavailable (first runs of a new source tag, customer just started using Antithesis, etc.):

1. Classify every `new` finding as **uncertain-novel**.
2. If a rerun is feasible, run M=2 more iterations of identical config. Reclassify per "Choosing M" rules.
3. If a rerun is NOT feasible (cost, scheduling, or customer policy), **do not stall**. Proceed to Step 3 with the finding marked uncertain-novel. The handoff package must explicitly state in its Caveats section that reproducibility was not confirmed.
4. Document in the output: "no prior runs available for source tag `<X>`; finding's reproducibility is unconfirmed; recommend a rerun before authoring a fix."

The workflow continues — uncertainty is a caveat, not a hard stop. The receiving SUT team can decide whether the evidence is sufficient.

## Edge cases

- **Finding present in `new` but `resolved` in last run.** Toggle pattern — schedule-volatile until proven otherwise.
- **Property name renamed across runs.** Treat the rename as a code change; reset history. The new name is novel.
- **Setup failure findings.** If the harness failed setup (`setup_complete` never fired or fired late), all findings in that run are tainted. Mark the run as setup-tainted and skip.
- **`Logging output was limited`.** Antithesis platform note, not a SUT finding. Always exclude from attribution.

## Output of this step

A table:

| Finding name | Bucket | Reason |
|---|---|---|
| ... | real-novel / real-persistent / schedule-volatile / workload-induced / uncertain-novel | "0/5 prior `new`" or "fired in fixv2,fixv3a; silent in fixv1,fixv4a,fixv4b" or "no source tag history" |

The table is the input to Step 3. **If the top finding is schedule-volatile, stop and report. Do not proceed to Step 3 for that finding.** Uncertain-novel findings DO proceed to Step 3 with explicit caveats.
