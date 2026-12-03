#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JOIN="$SCRIPT_DIR/evidence-join.sh"
PASS=0; FAIL=0
ok() { echo "ok - $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL - $1"; if [[ -n "${2:-}" ]]; then echo "$2" | sed 's/^/  /'; fi; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export TZ=UTC
export MERLIN_VAULT="$TMP/vault"
LOG="$MERLIN_VAULT/_career-log"
mkdir -p "$LOG/evidence"
BT=$'\x60'

cat > "$LOG/2026-11 Commit-Log.md" <<EOF
---
type: career-log
---
# November 2026 — Commit-Log

## 2026-11-02

### Abfallkalender (Straßen) – Parser (merlin-schreibt)
- **Zusammenfassung**: egal
> Rohdaten (nicht editieren) — 2 Commits:
> - ${BT}merlin-schreibt${BT} ${BT}aaaaaaa${BT} 2026-11-02 — fix(a): one (1 file changed, 1 insertion(+))
> - ${BT}merlin-schreibt${BT} ${BT}bbbbbbb${BT} 2026-11-02 — fix(b): two (1 file changed, 1 insertion(+))

## 2026-11-05

### Krisen-Dashboard (merlin-dashboard)
- **Impact**: Legacy
- **Offene Deutung**: Legacy
> Rohdaten (nicht editieren) — 1 Commit:
> - ${BT}merlin-dashboard${BT} ${BT}ccccccc${BT} 2026-11-05 — feat(k): three (1 file changed, 1 insertion(+))

### Mehrere Repos (merlin-spricht, merlin-dashboard)
> Rohdaten (nicht editieren) — 2 Commits:
> - ${BT}merlin-spricht${BT} ${BT}fffffff${BT} 2026-11-05 — feat(m): five (1 file changed, 1 insertion(+))
> - ${BT}merlin-dashboard${BT} ${BT}1234567${BT} 2026-11-05 — feat(m): six (1 file changed, 1 insertion(+))

### Unbelegt (merlin-dashboard)
> Rohdaten (nicht editieren) — 1 Commit:
> - ${BT}merlin-dashboard${BT} ${BT}eeeeeee${BT} 2026-11-05 — chore: four (1 file changed, 1 insertion(+))
EOF

cat > "$LOG/evidence/2026-11.ndjson" <<'EOF'
{"id":"ev-1111111111","repo":"merlin-schreibt","kind":"commit","ref":"aaaaaaa","date":"2026-11-02T10:00:00+01:00","commits":["aaaaaaa1111111111111111111111111111111111"],"quote":"q1","quote_sha":"x"}
{"id":"ev-2222222222","repo":"merlin-dashboard","kind":"pr","ref":"PR#9","date":"2026-11-05T09:00:00Z","commits":["ccccccc2222222222222222222222222222222222"],"quote":"q2 new","quote_sha":"x","pr_version":"v2","collected_at":"2026-12-03T10:00:00Z"}
{"id":"ev-3333333333","repo":"merlin-dashboard","kind":"pr","ref":"PR#9","date":"2026-11-05T09:00:00Z","commits":["ccccccc2222222222222222222222222222222222"],"quote":"q2 old","quote_sha":"x","pr_version":"v1","collected_at":"2026-12-01T10:00:00Z"}
{"id":"ev-4444444444","repo":"merlin-dashboard","kind":"commit","ref":"9999999","date":"2026-11-20T10:00:00+01:00","commits":["9999999444444444444444444444444444444444"],"quote":"q4","quote_sha":"x"}
{"id":"ev-5555555555","repo":"merlin-dashboard","kind":"commit","ref":"aaaaaaa","date":"2026-11-02T10:00:00+01:00","commits":["aaaaaaa5555555555555555555555555555555555"],"quote":"q5 same short hash, other repo","quote_sha":"x"}
{"id":"ev-7777777777","repo":"merlin-spricht","kind":"commit","ref":"fffffff","date":"2026-11-05T10:00:00+01:00","commits":["fffffff7777777777777777777777777777777777"],"quote":"q7","quote_sha":"x"}
{"id":"ev-8888888888","repo":"merlin-dashboard","kind":"commit","ref":"1234567","date":"2026-11-05T10:00:00+01:00","commits":["12345678888888888888888888888888888888888"],"quote":"q8","quote_sha":"x"}
EOF
cat > "$LOG/evidence/2026-12.ndjson" <<'EOF'
{"id":"ev-6666666666","repo":"merlin-schreibt","kind":"pr","ref":"PR#3","date":"2026-12-01T08:00:00Z","commits":["bbbbbbb6666666666666666666666666666666666"],"quote":"q6 PR merged in December, commit in a November unit","quote_sha":"x","pr_version":"v1","collected_at":"2026-12-03T10:00:00Z"}
EOF

run() { RC=0; OUT="$("$JOIN" "$@" 2>&1)" || RC=$?; }
check() { # name expected
  if [[ "$OUT" == "$2" && $RC -eq 0 ]]; then ok "$1"; else bad "$1 (exit $RC)" "$(diff <(printf '%s\n' "$2") <(printf '%s\n' "$OUT") || true)"; fi
}
expect_exit() { # name code args...
  local name="$1" code="$2"; shift 2
  run "$@"
  if [[ $RC -eq $code ]]; then ok "$name"; else bad "$name (exit $RC)" "$OUT"; fi
}

run --month 2026-11
EXPECTED='{"month":"2026-11","day":"2026-11-02","repo":"merlin-schreibt","title":"Abfallkalender (Straßen) – Parser","hashes":["aaaaaaa","bbbbbbb"],"evidence":["ev-1111111111","ev-6666666666"]}
{"month":"2026-11","day":"2026-11-05","repo":"merlin-dashboard","title":"Krisen-Dashboard","hashes":["ccccccc"],"evidence":["ev-2222222222"]}
{"month":"2026-11","day":"2026-11-05","repo":"merlin-spricht, merlin-dashboard","title":"Mehrere Repos","hashes":["1234567","fffffff"],"evidence":["ev-7777777777","ev-8888888888"]}
{"month":"2026-11","day":"2026-11-05","repo":"merlin-dashboard","title":"Unbelegt","hashes":["eeeeeee"],"evidence":[]}
{"month":"2026-11","unlinked":["ev-4444444444","ev-5555555555"]}'
check "units link to evidence, stale pr_version dropped, other repo not linked, rest unlinked; multi-repo heading links evidence of both repos" "$EXPECTED"

expect_exit "missing monthly note exits 2" 2 --month 2026-10
expect_exit "no arguments exits 2" 2
expect_exit "bad month exits 2" 2 --month 2026-13
expect_exit "unknown option exits 2" 2 --month 2026-11 --x

echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
