#!/bin/bash
# Lint a handoff package against required headings + quality rules.
# Usage: handoff-lint.sh <path-to-handoff.md>
# Exit 0 = pass, exit 1 = fail (with messages on stderr).

set -euo pipefail

if [ $# -ne 1 ]; then
    echo "usage: $0 <path-to-handoff.md>" >&2
    exit 1
fi

FILE="$1"
if [ ! -f "$FILE" ]; then
    echo "lint: file not found: $FILE" >&2
    exit 1
fi

FAIL=0

# Required H2 sections, in canonical order
REQUIRED=(
    "## Symptom"
    "## Reproduction"
    "## Evidence"
    "## Hypothesis"
    "## Caveats"
    "## Suggested next step"
)

# Presence + ordering check.
PREV_LINE=0
for h in "${REQUIRED[@]}"; do
    LINE=$(grep -n "^${h}\$" "$FILE" | head -1 | cut -d: -f1)
    if [ -z "$LINE" ]; then
        echo "lint: missing required heading: ${h}" >&2
        FAIL=1
        continue
    fi
    if [ "$LINE" -lt "$PREV_LINE" ]; then
        echo "lint: heading '${h}' (line $LINE) appears before earlier required heading (line $PREV_LINE) — sections must be in canonical order" >&2
        FAIL=1
    fi
    PREV_LINE=$LINE
done

# Reproduction must include image digests (or explicit absence reason).
if ! grep -qE "sha256:[a-f0-9]{64}" "$FILE" \
    && ! grep -qiE "^[-*]?\s*image digests?:\s*(unavailable|not available|not pinned|unknown|n/a)" "$FILE"; then
    echo "lint: Reproduction section missing pinned sha256 image digest. If unavailable, state 'image digests: unavailable' explicitly with a reason." >&2
    FAIL=1
fi

# Reproduction must include duration.
if ! grep -qE "[Dd]uration:.*[0-9]" "$FILE"; then
    echo "lint: Reproduction section missing duration" >&2
    FAIL=1
fi

# Caveats must not be vapid filler.
if grep -qiE "^[-*] +(some uncertainty|may not be|might not|possibly|some risk)" "$FILE"; then
    echo "lint: Caveats section contains filler ('some uncertainty', 'may not be', etc.). Each caveat must name a specific source." >&2
    FAIL=1
fi

# Symptom must be ≤2 sentences (rough check: ≤300 chars between heading and next H2).
SYMPTOM=$(awk '/^## Symptom$/{flag=1; next} /^## /{flag=0} flag' "$FILE" | tr -d '\n')
if [ ${#SYMPTOM} -gt 300 ]; then
    echo "lint: Symptom section is >300 chars; should be one sentence describing user-visible failure mode" >&2
    FAIL=1
fi

# Hypothesis must include either a file:line citation OR an explicit "no source access" disclaimer.
HYPOTHESIS=$(awk '/^## Hypothesis$/{flag=1; next} /^## /{flag=0} flag' "$FILE")
if echo "$HYPOTHESIS" | grep -qE "[a-zA-Z_/.][a-zA-Z_/.0-9-]*\.(c|cc|cpp|h|hpp|py|go|rs|java|js|ts):[0-9]+"; then
    : # has a citation, fine
elif echo "$HYPOTHESIS" | grep -qiE "(no source access|source unavailable|cannot cite source|sut source not available)"; then
    : # explicit no-source-access disclaimer, fine
else
    echo "lint: Hypothesis must include at least one source citation in file:line form (e.g., db/reqlog.c:2005). If source access is unavailable, state 'no source access' explicitly in the Hypothesis section." >&2
    FAIL=1
fi

# Self-congratulatory framing (not exhaustive — agent must self-review too).
if grep -qiE "(major bug|critical bug|impressive|landmark|breakthrough|first.{0,20}closure)" "$FILE"; then
    echo "lint: Self-congratulatory framing detected. Lead with mechanism, not impact framing." >&2
    FAIL=1
fi

if [ $FAIL -eq 0 ]; then
    echo "lint: $FILE — pass"
    exit 0
else
    echo "lint: $FILE — fail" >&2
    exit 1
fi
