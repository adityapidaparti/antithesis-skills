# Verification — Step 5c

How to claim a fix actually works. Two patterns: rerun-discipline (cheaper, doesn't require source revert) and A/B (rigorous, requires SUT source access).

**Rule of thumb**: a single post-fix run going silent is **not** verification. Schedule-volatility (per `references/attribution.md`) makes "next run silent" insufficient. You need either persistence-of-silence across multiple reruns OR a control + variant comparison.

## Rerun-discipline (default for binary-only customers)

When the customer's SUT vendor ships a fix, the customer can verify post-deploy without source access. Procedure:

### Pre-fix baseline (if not already run)

Run the unfixed image M times (M ≥ 3) under identical workload + harness + fault model + duration. Confirm the finding fires in ≥1 of M runs. This establishes that the bug reproduces.

If the finding does NOT fire in any of M runs, classify as schedule-volatile (see `references/attribution.md`) and stop. You can't verify a fix against a non-reproducing baseline.

### Post-fix runs

Run the fixed image M times (M ≥ 3) under the SAME workload + harness + fault model + duration. Required identical:
- Workload image digest (or version)
- Config / lrl
- Fault model webhook
- Duration
- Source tag (so the runs are grouped for cross-run analysis)

Verification verdict:
- **0 of M post-fix runs fire the finding** → fix appears to work. State this with explicit M.
- **<M but ≥1 of M fire** → partial reduction. Don't claim closure; investigate whether the fix is incomplete or the residual fires have a different shape.
- **All M fire** → fix doesn't work. Reopen.

Required for the verdict claim:
- Pin the post-fix image digest (`sha256:...`) in the writeup.
- Cite the M run report URLs.
- State the duration and fault model explicitly.

### Cost trade-off

- M=3 at 30min each: 90 min runtime, 3 reports.
- M=5 at 1h each: 5h runtime, 5 reports.

Antithesis schedule diversity grows with both M and duration. A single 5h run is often weaker than M=3 30-minute runs because the 5h run explores a similar schedule slice for a longer time, while 3 separate runs use 3 distinct seeds.

## A/B verification (requires source access)

Stronger rigor. Used when you have SUT source access and want to attribute a closure causally to a specific commit.

### Setup

1. Pick a base commit on the SUT branch (typically `main` or the customer's release branch).
2. **Control branch**: base + a commit that explicitly *removes* the fix lines. If the fix is a 7-line diff, the control commit reverts those 7 lines exactly. Goal: control = "what the SUT looks like without the fix" while everything else (build flags, dependencies, harness) is identical to variant.
3. **Variant branch**: base + a commit that adds the fix.
4. The diff `git diff control..variant` must be exactly the fix and nothing else. Confirm before building.

### Build + submit

1. Build server image from control. Pin server digest. Push to Antithesis registry.
2. Build server image from variant. Pin server digest. Push.
3. Submit two runs in parallel via `antithesis-launch`:
   - `--source <ab-id>` (same for both arms)
   - `--test-name <ab-id>-control` and `<ab-id>-variant`
   - Identical duration, fault model, workload digest, config digest, lrl.
4. Wait for both to complete. Don't intercept — Antithesis pins the digest at submit time, so even if you rebuild `:latest` between submits, the runs use the digests they were submitted with.

### Verdict

- **Control fires the finding, variant silent** → fix verified for this scenario. State with explicit run links + digests.
- **Both fire** → fix doesn't close the finding (or the finding is something else than what we think).
- **Neither fires** → control didn't reproduce. Cannot verify. Either rerun longer, or the bug isn't reproducible under this fault model.
- **Variant fires, control silent** → something's reversed; check that you didn't swap branches.

### Caveats to disclose

- 1h × 1 run per arm is informative for "the fix works on observed shape" but does NOT isolate whether each half of a multi-part fix is necessary. If the fix has multiple components and you want to know which is load-bearing, run additional arms (writer-only, reader-only).
- Symptom is signal-level only; in-principle silent corruption modes may not be caught.
- The "control reproduces" claim only holds for the schedules Antithesis explored in 1 hour — production shapes may differ.

State all of these explicitly in the verification writeup.

## Required outputs of verification

Verification writeup must include:

| Field | Required |
|-------|---------|
| Claim type | rerun-discipline OR A/B |
| Number of runs (M) | for rerun-discipline |
| Server image digests | for both arms (A/B) or for the fixed image (rerun) |
| Workload, config digests | identical across arms / runs |
| Duration | identical across arms / runs |
| Fault model | identical across arms / runs |
| Source tag | identical |
| Run report URLs | all of them |
| Finding name(s) under test | precise property name |
| Outcome per run | fires / silent |
| Verdict | verified / not verified / inconclusive |
| Caveats | named with specific source of uncertainty |

## Anti-patterns

- **"The next run was silent so the fix worked."** Insufficient. M=1 is not verification.
- **Claiming verification across multiple findings on a single A/B.** A/B verifies the *one* finding the diff plausibly affects. Other findings going silent in the same run is schedule-coincidence at best — explicitly disclaim.
- **Mixing fixes across arms.** The control and variant must differ by exactly the fix being tested. If both arms include unrelated changes, the comparison is invalid.
- **Mixing diagnostic patches across arms.** Either include the diagnostic in BOTH arms or NEITHER. One-side instrumentation is a binary difference that confounds the comparison.
- **Claiming necessity-and-sufficiency from a single A/B.** Necessity requires "without the fix the bug fires"; sufficiency requires "with the fix it doesn't"; full claim usually needs more than one A/B unless the diff is small enough that source review confirms the mechanism.

## Calibration

The comdb2 string_ref UAF A/B used 1h × 1 per arm. Result: control fired 3×, variant silent. Verdict was honest about the limitation: "verified for the observed shape under this fault model and duration; combined fix only, did not isolate which half is load-bearing." This is the minimum defensible level for a single-A/B verification.
