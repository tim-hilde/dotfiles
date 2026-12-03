#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLLECTOR="$SCRIPT_DIR/commit-collector.sh"
CONFIRM="$SCRIPT_DIR/commit-confirm.sh"
PASS=0; FAIL=0
check() { if [[ "$2" == "$3" ]]; then echo "ok - $1"; PASS=$((PASS+1)); else echo "FAIL - $1"; echo "  expected: $3"; echo "  actual:   $2"; FAIL=$((FAIL+1)); fi; }
contains() { if [[ "$2" == *"$3"* ]]; then echo "ok - $1"; PASS=$((PASS+1)); else echo "FAIL - $1 (missing: $3)"; FAIL=$((FAIL+1)); fi; }

# Helper: confirm every commit in an NDJSON stream (simulates the LLM having written
# the note, then acking the processed commits).
confirm_all() { # $1=ndjson  $2=vault
  printf '%s\n' "$1" | MERLIN_VAULT="$2" "$CONFIRM"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
REPO_BASE="$TMP/repos"; VAULT="$TMP/vault"
mkdir -p "$REPO_BASE/demo" "$VAULT/_career-log"
git -C "$REPO_BASE/demo" init -q
git -C "$REPO_BASE/demo" config user.name "Tim Hildebrandt"
git -C "$REPO_BASE/demo" config user.email "tim@example.com"
echo a > "$REPO_BASE/demo/a.txt"
git -C "$REPO_BASE/demo" add a.txt
git -C "$REPO_BASE/demo" commit -q -m "feat(core): add a"

OUT="$(MERLIN_REPO_BASE="$REPO_BASE" MERLIN_VAULT="$VAULT" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "json mentions repo" "$OUT" '"repo":"demo"'
contains "json mentions subject" "$OUT" 'feat(core): add a'
contains "json has hash field" "$OUT" '"hash":'
# NDJSON contract: exactly one compact JSON object per line (consumer counts/streams by line).
check "single commit is one line" "$(printf '%s' "$OUT" | grep -c '^{')" "1"
check "line is valid json" "$(printf '%s' "$OUT" | jq -c .repo 2>/dev/null)" '"demo"'

# ROOT-CAUSE REGRESSION: collect is READ-ONLY. Running collect alone must NOT write
# state, so an aborted run (note never written) re-offers the same commits next time.
check "collect writes no state" "$([[ -f "$VAULT/_career-log/.merlin-cv-tracker-state.json" ]] && echo yes || echo no)" "no"
OUT_AGAIN="$(MERLIN_REPO_BASE="$REPO_BASE" MERLIN_VAULT="$VAULT" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "uncommitted commit is re-offered (no data loss)" "$OUT_AGAIN" 'feat(core): add a'

# Now CONFIRM the collected commits (simulates note written + ack), then collect again.
confirm_all "$OUT" "$VAULT"
check "state file written after confirm" "$([[ -f "$VAULT/_career-log/.merlin-cv-tracker-state.json" ]] && echo yes)" "yes"
OUT2="$(MERLIN_REPO_BASE="$REPO_BASE" MERLIN_VAULT="$VAULT" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
check "after confirm, commit no longer offered" "$(echo -n "$OUT2" | tr -d '[:space:]')" ""

echo b > "$REPO_BASE/demo/b.txt"
git -C "$REPO_BASE/demo" add b.txt
git -C "$REPO_BASE/demo" commit -q -m "feat(core): add b"
OUT3="$(MERLIN_REPO_BASE="$REPO_BASE" MERLIN_VAULT="$VAULT" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "third run has new commit" "$OUT3" 'feat(core): add b'
check "third run lacks old commit" "$(echo "$OUT3" | grep -c 'add a' || true)" "0"

confirm_all "$OUT3" "$VAULT"
HASHCOUNT="$(jq '.repos.demo.processed_hashes | length' "$VAULT/_career-log/.merlin-cv-tracker-state.json")"
check "two hashes recorded after both confirms" "$HASHCOUNT" "2"

# confirm is idempotent: re-confirming the same commit doesn't duplicate hashes.
confirm_all "$OUT3" "$VAULT"
HASHCOUNT2="$(jq '.repos.demo.processed_hashes | length' "$VAULT/_career-log/.merlin-cv-tracker-state.json")"
check "re-confirm does not duplicate" "$HASHCOUNT2" "2"

# --- merge exclusion + stat field ---
TMP2="$(mktemp -d)"; REPO_BASE2="$TMP2/repos"; VAULT2="$TMP2/vault"
mkdir -p "$REPO_BASE2/m" "$VAULT2/_career-log"
git -C "$REPO_BASE2/m" init -q -b main
git -C "$REPO_BASE2/m" config user.name "Tim Hildebrandt"
git -C "$REPO_BASE2/m" config user.email "tim@example.com"
echo base > "$REPO_BASE2/m/base.txt"; git -C "$REPO_BASE2/m" add .; git -C "$REPO_BASE2/m" commit -q -m "chore: base"
git -C "$REPO_BASE2/m" checkout -q -b feat/x
echo x > "$REPO_BASE2/m/x.txt"; git -C "$REPO_BASE2/m" add .; git -C "$REPO_BASE2/m" commit -q -m "feat(x): real work"
git -C "$REPO_BASE2/m" checkout -q main
git -C "$REPO_BASE2/m" merge -q --no-ff feat/x -m "Merge pull request #42 from org/feat/x"
OUTM="$(MERLIN_REPO_BASE="$REPO_BASE2" MERLIN_VAULT="$VAULT2" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "real commit present" "$OUTM" 'feat(x): real work'
check "merge commit absent" "$(echo "$OUTM" | grep -c 'Merge pull request' || true)" "0"
contains "json has stat field" "$OUTM" '"stat":'
# NDJSON: line count must equal object count (jq -s parses the whole stream into an array).
check "merge-test lines == object count" \
  "$(printf '%s\n' "$OUTM" | grep -c '^{')" \
  "$(printf '%s\n' "$OUTM" | jq -s 'length')"
rm -rf "$TMP2"

# I1: per-repo failure isolation. A broken ".git" (empty dir) must not abort the
# collect run; the good repo's commit is still emitted.
TMP3="$(mktemp -d)"; REPO_BASE3="$TMP3/repos"; VAULT3="$TMP3/vault"
mkdir -p "$REPO_BASE3/good" "$REPO_BASE3/bad/.git" "$VAULT3/_career-log"
git -C "$REPO_BASE3/good" init -q
git -C "$REPO_BASE3/good" config user.name "Tim Hildebrandt"
git -C "$REPO_BASE3/good" config user.email "tim@example.com"
echo g > "$REPO_BASE3/good/g.txt"; git -C "$REPO_BASE3/good" add .; git -C "$REPO_BASE3/good" commit -q -m "feat(good): survives bad repo"
OUTI="$(MERLIN_REPO_BASE="$REPO_BASE3" MERLIN_VAULT="$VAULT3" MERLIN_AUTHOR="Tim" "$COLLECTOR" 2>/dev/null)"
contains "good repo emitted despite broken sibling" "$OUTI" 'feat(good): survives bad repo'
rm -rf "$TMP3"

# M2.1: hash is exactly 40 lowercase hex chars (the invariant dedupe relies on).
TMP4="$(mktemp -d)"; REPO_BASE4="$TMP4/repos"; VAULT4="$TMP4/vault"
mkdir -p "$REPO_BASE4/h" "$VAULT4/_career-log"
git -C "$REPO_BASE4/h" init -q
git -C "$REPO_BASE4/h" config user.name "Tim Hildebrandt"
git -C "$REPO_BASE4/h" config user.email "tim@example.com"
echo h > "$REPO_BASE4/h/h.txt"; git -C "$REPO_BASE4/h" add .; git -C "$REPO_BASE4/h" commit -q -m "feat(h): hash check"
OUTH="$(MERLIN_REPO_BASE="$REPO_BASE4" MERLIN_VAULT="$VAULT4" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
FIRST_HASH="$(echo "$OUTH" | jq -r .hash | head -n1)"
check "hash is 40 chars" "${#FIRST_HASH}" "40"
check "hash is full 40-hex" "$([[ "$FIRST_HASH" =~ ^[0-9a-f]{40}$ ]] && echo yes)" "yes"

# M2.2: dedupe is driven by the HASH WATERMARK, not --since. After confirm, a second
# collect with a WIDE since window (commit still in candidate range) must NOT re-emit.
confirm_all "$OUTH" "$VAULT4"
OUTH2="$(MERLIN_REPO_BASE="$REPO_BASE4" MERLIN_VAULT="$VAULT4" MERLIN_AUTHOR="Tim" MERLIN_BOOTSTRAP_SINCE='1 year ago' "$COLLECTOR")"
check "wide since does not re-emit confirmed hash" "$(echo -n "$OUTH2" | tr -d '[:space:]')" ""
rm -rf "$TMP4"

# CHRONOLOGY: output must be globally sorted oldest-first ACROSS repos, so the LLM
# processes commits in time order (not repo-by-repo). Build two repos with interleaved
# dates and assert the emitted date sequence is non-decreasing.
TMP5="$(mktemp -d)"; REPO_BASE5="$TMP5/repos"; VAULT5="$TMP5/vault"
mkdir -p "$REPO_BASE5/r1" "$REPO_BASE5/r2" "$VAULT5/_career-log"
for r in r1 r2; do
  git -C "$REPO_BASE5/$r" init -q
  git -C "$REPO_BASE5/$r" config user.name "Tim Hildebrandt"
  git -C "$REPO_BASE5/$r" config user.email "tim@example.com"
done
# interleave commit dates between the two repos
GIT_AUTHOR_DATE="2026-05-01T10:00:00" GIT_COMMITTER_DATE="2026-05-01T10:00:00" git -C "$REPO_BASE5/r1" commit -q --allow-empty -m "r1 day1"
GIT_AUTHOR_DATE="2026-05-02T10:00:00" GIT_COMMITTER_DATE="2026-05-02T10:00:00" git -C "$REPO_BASE5/r2" commit -q --allow-empty -m "r2 day2"
GIT_AUTHOR_DATE="2026-05-03T10:00:00" GIT_COMMITTER_DATE="2026-05-03T10:00:00" git -C "$REPO_BASE5/r1" commit -q --allow-empty -m "r1 day3"
GIT_AUTHOR_DATE="2026-05-04T10:00:00" GIT_COMMITTER_DATE="2026-05-04T10:00:00" git -C "$REPO_BASE5/r2" commit -q --allow-empty -m "r2 day4"
OUTC="$(MERLIN_REPO_BASE="$REPO_BASE5" MERLIN_VAULT="$VAULT5" MERLIN_AUTHOR="Tim" MERLIN_BOOTSTRAP_SINCE='2 years ago' "$COLLECTOR")"
DATES="$(printf '%s\n' "$OUTC" | jq -r .date)"
SORTED="$(printf '%s\n' "$DATES" | sort)"
check "output is globally chronological (oldest first)" "$DATES" "$SORTED"
# also confirm interleaving across repos is preserved in order
SUBJECTS="$(printf '%s\n' "$OUTC" | jq -r .subject | tr '\n' ',')"
check "cross-repo time order" "$SUBJECTS" "r1 day1,r2 day2,r1 day3,r2 day4,"
rm -rf "$TMP5"

# A batch larger than ARG_MAX (~1 MB on macOS) must confirm. A capture after a long gap
# (5,887 commits, 1.5 MB) failed with "Argument list too long".
TMP6="$(mktemp -d)"; mkdir -p "$TMP6/_career-log"
BIG="$(awk 'BEGIN { s = sprintf("%250s", ""); gsub(/ /, "x", s); for (i = 1; i <= 6000; i++) printf "{\"repo\":\"big\",\"hash\":\"%040x\",\"date\":\"2026-05-01T10:00:00+02:00\",\"subject\":\"%s\",\"stat\":\"\"}\n", i, s }')"
check "test batch exceeds 1 MB" "$(( $(printf '%s' "$BIG" | wc -c) > 1048576 ))" "1"
printf '%s\n' "$BIG" | MERLIN_VAULT="$TMP6" "$CONFIRM" 2>/dev/null || true
check "batch over 1 MB is confirmed" "$(jq '.repos.big.processed_hashes | length' "$TMP6/_career-log/.merlin-cv-tracker-state.json" 2>/dev/null)" "6000"
rm -rf "$TMP6"

# The hash cap must drop the oldest confirmed hashes, not the lexicographically smallest:
# a dropped recent hash falls inside the collector's --since window and is re-offered.
TMP7="$(mktemp -d)"; mkdir -p "$TMP7/_career-log"
OLD1='{"repo":"c","hash":"ffffffffffffffffffffffffffffffffffffffa1","date":"2026-05-01T10:00:00+02:00","subject":"old 1","stat":""}'
OLD2='{"repo":"c","hash":"ffffffffffffffffffffffffffffffffffffffa2","date":"2026-05-02T10:00:00+02:00","subject":"old 2","stat":""}'
NEW1='{"repo":"c","hash":"00000000000000000000000000000000000000b1","date":"2026-05-03T10:00:00+02:00","subject":"new 1","stat":""}'
NEW2='{"repo":"c","hash":"00000000000000000000000000000000000000b2","date":"2026-05-04T10:00:00+02:00","subject":"new 2","stat":""}'
printf '%s\n' "$OLD1" "$OLD2" | MERLIN_VAULT="$TMP7" MERLIN_HASH_CAP=3 "$CONFIRM"
printf '%s\n' "$NEW1" "$NEW2" | MERLIN_VAULT="$TMP7" MERLIN_HASH_CAP=3 "$CONFIRM"
check "cap keeps the newest confirmed hashes" \
  "$(jq -r '.repos.c.processed_hashes | map(.[-2:]) | join(",")' "$TMP7/_career-log/.merlin-cv-tracker-state.json")" "a2,b1,b2"
rm -rf "$TMP7"

# The collector reads the integration branch on origin, not the checked-out branch.
mk_repo() { # $1=repo dir
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config user.name "Tim Hildebrandt"
  git -C "$1" config user.email "tim@example.com"
}
TMP8="$(mktemp -d)"; mkdir -p "$TMP8/vault/_career-log"
mk_repo "$TMP8/repos/a"
git -C "$TMP8/repos/a" commit -q --allow-empty -m "chore: base"
git -C "$TMP8/repos/a" checkout -q -b integ
git -C "$TMP8/repos/a" commit -q --allow-empty -m "feat: merged work"
git -C "$TMP8/repos/a" update-ref refs/remotes/origin/staging integ
git -C "$TMP8/repos/a" checkout -q main
git -C "$TMP8/repos/a" checkout -q -b feat/x
git -C "$TMP8/repos/a" commit -q --allow-empty -m "feat: wip feature"
OUT8="$(MERLIN_REPO_BASE="$TMP8/repos" MERLIN_VAULT="$TMP8/vault" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "integration branch commit is collected" "$OUT8" 'feat: merged work'
check "unmerged work on checked-out branch is not collected" "$(echo "$OUT8" | grep -c 'wip feature' || true)" "0"
rm -rf "$TMP8"

TMP9="$(mktemp -d)"; mkdir -p "$TMP9/vault/_career-log"
mk_repo "$TMP9/repos/b"
git -C "$TMP9/repos/b" commit -q --allow-empty -m "feat: on dev"
git -C "$TMP9/repos/b" update-ref refs/remotes/origin/dev HEAD
git -C "$TMP9/repos/b" checkout -q -b feat/y
git -C "$TMP9/repos/b" commit -q --allow-empty -m "feat: wip y"
OUT9="$(MERLIN_REPO_BASE="$TMP9/repos" MERLIN_VAULT="$TMP9/vault" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "origin/dev is used when it is the only integration ref" "$OUT9" 'feat: on dev'
check "origin/dev: checked-out branch is not collected" "$(echo "$OUT9" | grep -c 'wip y' || true)" "0"
rm -rf "$TMP9"

# A stale origin/dev must not hide a newer origin/main: both are read.
TMP11="$(mktemp -d)"; mkdir -p "$TMP11/vault/_career-log"
mk_repo "$TMP11/repos/s"
git -C "$TMP11/repos/s" commit -q --allow-empty -m "feat: old on dev"
git -C "$TMP11/repos/s" update-ref refs/remotes/origin/dev HEAD
git -C "$TMP11/repos/s" commit -q --allow-empty -m "feat: new on main"
git -C "$TMP11/repos/s" update-ref refs/remotes/origin/main HEAD
git -C "$TMP11/repos/s" checkout -q -b feat/z
git -C "$TMP11/repos/s" commit -q --allow-empty -m "feat: wip z"
OUT11="$(MERLIN_REPO_BASE="$TMP11/repos" MERLIN_VAULT="$TMP11/vault" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "commit only on origin/main is collected next to a stale origin/dev" "$OUT11" 'feat: new on main'
contains "commit on origin/dev is still collected" "$OUT11" 'feat: old on dev'
check "commit reachable from both refs appears once" "$(echo "$OUT11" | grep -c 'feat: old on dev' || true)" "1"
check "stale dev + main: checked-out branch is not collected" "$(echo "$OUT11" | grep -c 'wip z' || true)" "0"
rm -rf "$TMP11"

# The since window is backdated 60 days from last_processed_at: a commit from 50 days
# before it, not in processed_hashes, is still found; one from 70 days before is not.
TMP10="$(mktemp -d)"; mkdir -p "$TMP10/vault/_career-log"
mk_repo "$TMP10/repos/w"
GIT_AUTHOR_DATE="2026-03-11T10:00:00+02:00" GIT_COMMITTER_DATE="2026-03-11T10:00:00+02:00" git -C "$TMP10/repos/w" commit -q --allow-empty -m "feat: seventy days back"
GIT_AUTHOR_DATE="2026-03-31T10:00:00+02:00" GIT_COMMITTER_DATE="2026-03-31T10:00:00+02:00" git -C "$TMP10/repos/w" commit -q --allow-empty -m "feat: fifty days back"
echo '{"repos":{"w":{"last_processed_at":"2026-05-20T10:00:00+02:00","processed_hashes":[]}}}' > "$TMP10/vault/_career-log/.merlin-cv-tracker-state.json"
OUT10="$(MERLIN_REPO_BASE="$TMP10/repos" MERLIN_VAULT="$TMP10/vault" MERLIN_AUTHOR="Tim" "$COLLECTOR")"
contains "window reaches 50 days back from last_processed_at" "$OUT10" 'feat: fifty days back'
check "window stops before 70 days back" "$(echo "$OUT10" | grep -c 'seventy days back' || true)" "0"
rm -rf "$TMP10"

echo; echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
