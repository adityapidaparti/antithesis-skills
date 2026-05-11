# Diagnostic patches — Step 5b

The pivot when speculative fixes don't work and the abort path is unlogged. **Try `antithesis-debug` (multiverse debugger) FIRST** — if you can capture a backtrace at the abort site without modifying SUT source, do it that way.

A diagnostic patch is a fallback when:
- The abort path is unlogged (Step 3 surrounding-logs query returned 0 hits for all common abort banners), AND
- The multiverse debugger can't reach the moment cleanly (e.g., signal-handler context, very early boot), AND
- The user has SUT source access AND can rebuild + redeploy.

Get explicit user confirmation before authoring instrumentation. Do not ship code modifications speculatively.

## Trigger rule

Pivot to instrumentation after **2-3 speculative fix iterations on the same finding without closure**. Hard cap. The fixv1→fixv4b pattern from the comdb2 engagement burned ~2 weeks because we didn't pivot at iteration 3.

## Templates

### SIGABRT pre-handler (most useful general-purpose)

For any SUT that calls `abort()` somewhere unlogged. Installs a `sigaction` handler in `main()` that dumps thread name, `si_code`, `si_pid`, and a cheap backtrace, then chains to the default handler.

C/Linux pattern (~30 lines, used in production for the comdb2 string_ref UAF investigation):

```c
#include <signal.h>
#include <execinfo.h>
#include <pthread.h>
#include <syscall.h>
#include <unistd.h>

static void sigabrt_prehandler(int sig, siginfo_t *si, void *ctx) {
    static const char banner[] = "__SIGABRT_PREHANDLER_FIRED__\n";
    char tname[16] = "unknown";
    void *frames[64];
    int nframes;

    (void)ctx;
    /* write(2) is async-signal-safe; banner is a static string. */
    write(STDERR_FILENO, banner, sizeof(banner) - 1);

#ifdef __linux__
    pthread_getname_np(pthread_self(), tname, sizeof(tname));
    tname[sizeof(tname) - 1] = '\0';
#endif

    /* dprintf is async-signal-safe per POSIX (no stdio buffering, fd-only).
       Avoid fprintf — it acquires the FILE* lock which may deadlock. */
    dprintf(STDERR_FILENO,
            "__SIGABRT_PREHANDLER__ thread=%s tid=%ld sig=%d si_pid=%ld si_code=%d\n",
            tname, (long)syscall(SYS_gettid), sig,
            si ? (long)si->si_pid : 0L,
            si ? si->si_code : 0);

    /* backtrace_symbols_fd is documented async-signal-safe; uses write(2). */
    nframes = backtrace(frames, sizeof(frames) / sizeof(frames[0]));
    backtrace_symbols_fd(frames, nframes, STDERR_FILENO);

    /* Chain to default handler so abort() still terminates the process. */
    signal(SIGABRT, SIG_DFL);
    raise(SIGABRT);
}

void install_sigabrt_prehandler(void) {
    /* Pre-warm libgcc_s before installing — backtrace() dlopens libgcc_s
       on first call, and dlopen is NOT async-signal-safe. */
    void *prewarm[2];
    (void)backtrace(prewarm, 2);

    struct sigaction sa = {0};
    sa.sa_sigaction = sigabrt_prehandler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGABRT, &sa, NULL);
}
```

Call `install_sigabrt_prehandler()` once early in `main()`. Resolve backtrace addrs with `addr2line -e <binary> <addr>` against the same binary that ran. The `__SIGABRT_PREHANDLER_FIRED__` banner is intentionally unique so `antithesis-query-logs` can find it cleanly.

**Key properties:**
- All write paths are async-signal-safe: `write(2)` for the static banner, `dprintf` for formatted output (POSIX-safe — uses the fd directly with no FILE* lock), `backtrace_symbols_fd` for stack frames (documented async-signal-safe).
- The libgcc_s prewarm at install time is critical — without it, `backtrace()` may try to `dlopen("libgcc_s.so.1", ...)` on first invocation inside the signal handler, which can deadlock if the dynamic linker's lock is held.
- `si_code = SI_TKILL` (= -6 on Linux) means the abort came from `tgkill` inside the process — i.e., `abort()` calling `raise(SIGABRT)` on its own thread. Distinguishes internal aborts from external `kill -6`.
- The handler does NOT chain to a saved previous handler (no `prev_sigabrt`). Instead it sets `SIG_DFL` and re-raises. This is simpler and still preserves abort termination semantics.
- Banner is greppable. Search Antithesis log explorer for the exact string to find all fires across all timelines.

**Do NOT use `fprintf(stderr, ...)` in a signal handler.** `fprintf` acquires the stdio FILE* lock, which the interrupted thread may already hold — deadlock. This is the most common mistake when authoring SIGABRT handlers.

### Log point at suspected panic site

When the abort path is in a known function but you don't know which call site is firing, drop a banner-only log at each candidate site:

```c
fprintf(stderr, "__PANIC_SITE_A__ %s:%d cnt=%d\n", __FILE__, __LINE__, cnt);
```

Make each site's banner unique (`__PANIC_SITE_A__`, `__PANIC_SITE_B__`, ...) so log search distinguishes them. Run; count which banner fires.

### Reqlog tag injection

For SUTs with structured logging, tag a specific code path with a unique field:

```c
reqlog_logf(logger, REQL_INFO, "__BUG_HUNT_TAG__=path_X");
```

Then `antithesis-query-logs` can correlate with property failures.

## Diagnostic-patch discipline

1. **Single banner string per site.** No `printf` of variable values that aren't grep-stable. The point is to count fires, not pretty-print state.
2. **Async-signal-safe primitives only in signal handlers.** No `malloc`, no `printf`, no mutex acquisition in the handler itself. Use `write(2)` to stderr.
3. **Revert before claiming a fix.** The diagnostic-patch run is for evidence collection, not for the fix-verification A/B. Strip the patch when comparing fixed-vs-unfixed builds, OR include it in BOTH arms of the A/B (not just one — that introduces a binary-difference confound).
4. **Cleanup commit message.** When you ship the patch, commit message should say "diagnostic — revert before fix verification." Makes the cleanup obvious later.

## Anti-patterns

- **Shipping a fix at the same time as the diagnostic.** Diagnose first, fix second. Mixing them means you can't tell whether the diagnostic or the fix changed behavior.
- **Adding instrumentation that isn't async-signal-safe in signal context.** `printf` in a SIGABRT handler can deadlock (acquires stdio lock, may already be held). Use `write(2)`.
- **Forgetting to pin the binary's debug info.** Without `-g` symbols, `addr2line` won't resolve. Make sure the SUT build pipeline emits debug info or a separate debug package, and pin its digest alongside the run image.
- **Iterating diagnostic patches >2 rounds.** If patch v1 didn't capture useful evidence, the second iteration might be fine — but the third probably means the bug is somewhere your instrumentation can't see. Pivot to multiverse debugger.

## Calibration

The comdb2 string_ref UAF was found via this exact pattern: 4 speculative fixes failed (fixv1-fixv4b), pivoted to a 58-line SIGABRT pre-handler, next 30-min run captured 19 backtraces, addr2line resolved them cleanly, root cause was identified by reading the resolved backtrace + the lock-discipline asymmetry in the source. Fix shipped 2 days later.
