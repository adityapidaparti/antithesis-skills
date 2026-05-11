# Evidence package — Step 3 checklist

Once a finding is classified as real-novel or real-persistent (per `references/attribution.md`), collect the evidence below before forming a hypothesis. Each row is required unless the finding type explicitly excludes it.

## Required for all findings

### Failing-example envelope

For each failing example reported by `antithesis-triage`, capture:

| Field | Source |
|---|---|
| Virtual time (`vt`) | failing-example panel |
| Host / container | failing-example panel |
| Thread name | failing-example panel (when present) |
| Signal (if crash) | `processes_terminated_with_signal` event |
| `si_code` (if crash) | `processes_terminated_with_signal` event — distinguishes internal `tgkill` (SI_TKILL = -6) from external kill |
| Failing-example index | counter in panel |

Do this for ≥3 failing examples if available — schedule-coincidence in attribution doesn't apply *within* a single run, but multiple examples confirm reproducibility within the run and may show different vt/host shapes.

### Surrounding logs (call `antithesis-query-logs`)

Run a temporal query for each failing-example vt with a ±5s window. Search terms (one query each, count results):

- `LOGMSG_FATAL` — comdb2-style fatal log macro; adjust per-SUT if different convention
- `PANIC` — common panic banner
- `FATAL` — generic fatal log
- `Assertion failed` / `assert` — libc assertion failure
- `SEGV` — segfault log
- The SUT's name for any custom abort banner (e.g., comdb2's `__SIGABRT_PREHANDLER_FIRED__`)
- The thread name from the envelope (e.g., `watchdog_thread`)

Output: a table of search-string → count → first-match vt → first-match host. This identifies whether the abort path is logged at all. **Note "abort path is unlogged" explicitly if every search returns 0** — that indicates the abort goes through a path the SUT did not instrument and may need a diagnostic patch (see `references/diagnostic-patches.md`).

### Fault state at vt

What faults were active at the failing-example vt? Pull from the run's fault timeline. Examples:

- Network partition between hosts X and Y
- Process pause on host Z
- Disk fault (if the fault model includes them)

If no fault was active, that's a strong signal — either the bug fires under load alone, or the fault timeline lookup missed something.

### Cluster-mate state (multi-node SUTs only)

For each non-failing-example host:

- Were they coherent / available / partitioned at vt?
- Was election in progress?
- Were they receiving replication?

This distinguishes "cascade from upstream failure on another host" from "independent failure." See `antithesis-triage`'s "Verify cascade vs independent failures" workflow if you need to test the hypothesis with a temporal log query.

### Backtrace (crash findings only)

If the finding is `processes_terminated_with_signal`:

- Was a SIGABRT pre-handler installed in the SUT? Search for its banner string.
- If yes, capture the backtrace addresses + thread name + si_code.
- If no, note "no backtrace available" and recommend either `antithesis-debug` (multiverse breakpoint at a suspected abort site) or a diagnostic patch (see `references/diagnostic-patches.md`).

If you have backtrace addresses and SUT source access:
- Pull the SUT image's debug info (look up image digest → download from registry → `addr2line -e <binary> <addr>` for each frame).
- Resolve to symbol + file + line.
- Document the call chain.

## Optional but valuable

### In-flight workload state at vt

What were the workload drivers doing at vt? Sample log queries:

- "transfer succeeded" / "read returned" lines from the workload at vt-2s to vt+1s
- Number of in-flight queries on the failing host

This sometimes reveals that the failing example correlates with a specific workload pattern (e.g., the failing thread was always processing a long-running query at the moment the abort fired — suggests the bug is on the long-query path, narrows the hypothesis space).

### Property-family correlation

If the finding has sibling properties (e.g., `bank.sum_...`, `bank.read_only.sum_...`, `bank.anytime.sum_...`), cross-check whether the siblings fired in the same run. Sibling correlation patterns:

- All siblings fire → likely a single underlying mechanism affecting all witnessing paths
- Only some siblings fire → the silent siblings' witnessing path doesn't reach the bug
- Siblings flicker independently → likely schedule-volatile in attribution sense

## Output of this step

A structured markdown block:

```markdown
## Finding: <property name>

### Failing examples (3)
| # | vt | host | thread | signal | si_code |
|---|----|------|--------|--------|---------|
| 1 | 115.6s | m5 | watchdog_thread | 6 | SI_TKILL |
| ... |

### Surrounding logs (±5s of vt 115.6s)
| Search | Count | First vt | First host |
|--------|-------|----------|------------|
| `__SIGABRT_PREHANDLER_FIRED__` | 1 | 115.599s | m5 |
| `PANIC` | 0 | - | - |
| ... |

### Fault state at vt 115.6s
- Network partition: m5 ↔ m1, m5 ↔ m2 (active since 110s)

### Cluster-mate state at vt 115.6s
- m1, m2: partitioned from m5; election in progress
- m3, m4: coherent

### Backtrace (from pre-handler at vt 115.599s)
- get_ref           util/string_ref.c:77
- reqlog_set_sql    db/reqlog.c:1515
- reqlog_long_running_clnt  db/reqlog.c:2076
```

This package is the input to Step 4 (codex-reviewed hypothesis) and the basis of the Step 5a handoff package.
