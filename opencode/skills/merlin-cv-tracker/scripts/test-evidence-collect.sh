#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLLECT="$SCRIPT_DIR/evidence-collect.sh"
PASS=0; FAIL=0
check() { if [[ "$2" == "$3" ]]; then echo "ok - $1"; PASS=$((PASS+1)); else echo "FAIL - $1"; echo "  expected: $3"; echo "  actual:   $2"; FAIL=$((FAIL+1)); fi; }
contains() { if [[ "$2" == *"$3"* ]]; then echo "ok - $1"; PASS=$((PASS+1)); else echo "FAIL - $1 (missing: $3)"; FAIL=$((FAIL+1)); fi; }

export TZ=Europe/Berlin
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
REPOS="$TMP/repos"; VAULT="$TMP/vault"
mkdir -p "$REPOS/demo" "$VAULT/_career-log"
R="$REPOS/demo"
git -C "$R" init -q -b main
git -C "$R" config user.name "Tim Hildebrandt"
git -C "$R" config user.email "tim@example.com"

commit_at() { # $1=iso date  $2=message ; stages everything in the worktree
  git -C "$R" add -A
  GIT_AUTHOR_DATE="$1" GIT_COMMITTER_DATE="$1" git -C "$R" commit -q --allow-empty -m "$2"
}
run() { MERLIN_REPO_BASE="$REPOS" MERLIN_VAULT="$VAULT" MERLIN_GH_ORG= "$COLLECT" "$@"; }
EV="$VAULT/_career-log/evidence/2026-11.ndjson"

mkdir -p "$R/docs/superpowers/research" "$R/src"
echo 'In replays, the model gave the wrong number in 9 of 32 runs.' > "$R/docs/superpowers/research/x.md"
echo 'In replays, the model gave the wrong number in 9 of 32 runs.' > "$R/src/notes.md"
printf '| Stadt | Alt | Neu |\n|---|---|---|\n| Freiburg | 75.4 %% | 91.8 %% |\n' > "$R/docs/superpowers/research/table.md"
commit_at "2026-11-10T10:00:00+01:00" "$(printf 'feat: add lookup\n\nMeasured on 1238 streets: no list 75.4 %%, shipped list 91.8 %%\n\nTrefferquote stieg von 75 auf 92 Prozent\n\n9 von 32 Läufen falsch\n\nRefs: ADR-12\n\nBump to v4\n')"
H1="$(git -C "$R" rev-parse HEAD)"
S1="$(git -C "$R" rev-parse --short=7 HEAD)"

FILLER="We looked at the situation carefully and wrote down what happened in the end."
commit_at "2026-11-12T10:00:00+01:00" "$(printf 'perf: tune\n\n%s %s %s Latency fell from 820 ms to 410 ms. %s %s\n' "$FILLER" "$FILLER" "$FILLER" "$FILLER" "$FILLER")"
H2="$(git -C "$R" rev-parse HEAD)"

commit_at "2026-11-14T10:00:00+01:00" "$(printf 'perf: wrapped\n\nLatency fell from 820 ms\nto 410 ms after the cache.\n\n- Recall rose to 97.9 %%\n- No metric here\n')"
H3="$(git -C "$R" rev-parse HEAD)"

commit_at "2026-11-18T23:00:00+01:00" "$(printf 'perf: until day\n\nCut p95 from 900 ms to 450 ms\n')"
commit_at "2026-11-25T10:00:00+01:00" "$(printf 'fix: later\n\nDropped errors to 0.5 %%\n')"

OUT="$(run --since 2026-11-01 --until 2026-11-17)"
check "stdout counts new records" "$OUT" "evidence: $(wc -l < "$EV" | tr -d ' ') new"
check "evidence file lands in the month of the commit" "$([[ -f "$EV" ]] && echo yes)" "yes"

Q() { jq -r "$1" "$EV"; }
check "english metric body is a commit quote" \
  "$(Q 'select(.kind=="commit" and .ref=="'"$S1"'") | .quote' | grep -cxF 'Measured on 1238 streets: no list 75.4 %, shipped list 91.8 %')" "1"
check "commit record carries the full hash" \
  "$(Q 'select(.quote|startswith("Measured on")) | .commits | join(",")')" "$H1"
check "commit record carries repo and committer date" \
  "$(Q 'select(.quote|startswith("Measured on")) | .repo + " " + .date')" "demo 2026-11-10T10:00:00+01:00"
check "german percent line is a record" "$(Q 'select(.quote=="Trefferquote stieg von 75 auf 92 Prozent") | .kind')" "commit"
check "german N von M line is a record" "$(Q 'select(.quote=="9 von 32 Läufen falsch") | .kind')" "commit"
check "ADR reference is no record" "$(Q '.quote' | grep -c 'ADR-12' || true)" "0"
check "version bump is no record" "$(Q '.quote' | grep -c 'Bump to v4' || true)" "0"

check "doc under docs/**/research is a doc record" \
  "$(Q 'select(.kind=="doc" and (.ref|startswith("docs/superpowers/research/x.md"))) | .ref')" "docs/superpowers/research/x.md@$S1"
check "doc record quote is the line" \
  "$(Q 'select(.kind=="doc" and (.ref|startswith("docs/superpowers/research/x.md"))) | .quote')" "In replays, the model gave the wrong number in 9 of 32 runs."
check "same line in src/notes.md is ignored" "$(Q 'select(.kind=="doc") | .ref' | grep -c 'src/notes.md' || true)" "0"
check "doc table row is one quote" \
  "$(Q 'select(.kind=="doc" and (.ref|startswith("docs/superpowers/research/table.md"))) | .quote')" "| Freiburg | 75.4 % | 91.8 % |"

check "long line yields only the matching sentence" \
  "$(Q 'select(.commits==["'"$H2"'"]) | .quote')" "Latency fell from 820 ms to 410 ms."

check "hard-wrapped lines are joined into one sentence" \
  "$(Q 'select(.commits==["'"$H3"'"] and (.quote|startswith("Latency"))) | .quote')" "Latency fell from 820 ms to 410 ms after the cache."
check "list item with metric is quoted alone" \
  "$(Q 'select(.commits==["'"$H3"'"] and (.quote|startswith("- Recall"))) | .quote')" "- Recall rose to 97.9 %"
check "list item without metric is not quoted" "$(Q '.quote' | grep -c 'No metric here' || true)" "0"

check "record fields" "$(Q 'select(.kind=="doc") | keys | join(",")' | sort -u)" "commits,date,id,kind,quote,quote_sha,ref,repo"
QUOTE="Trefferquote stieg von 75 auf 92 Prozent"
check "quote_sha is sha256 of the quote" \
  "$(Q 'select(.quote=="'"$QUOTE"'") | .quote_sha')" "$(printf '%s' "$QUOTE" | shasum -a 256 | cut -d' ' -f1)"
check "id is ev- plus 10 hex of sha256(repo|kind|ref|quote)" \
  "$(Q 'select(.quote=="'"$QUOTE"'") | .id')" "ev-$(printf 'demo|commit|%s|%s' "$S1" "$QUOTE" | shasum -a 256 | cut -c1-10)"

check "until excludes later commits" "$(Q '.quote' | grep -c 'p95\|0.5 %' || true)" "0"
OUT2="$(run --since 2026-11-01 --until 2026-11-18)"
check "until is inclusive: 23:00 commit of the last day is collected" "$OUT2" "evidence: 1 new"
contains "inclusive commit is in the file" "$(Q '.quote')" "Cut p95 from 900 ms to 450 ms"
LINES="$(wc -l < "$EV" | tr -d ' ')"
OUT3="$(run --since 2026-11-01 --until 2026-11-18)"
check "second run adds nothing" "$OUT3" "evidence: 0 new"
check "second run keeps the line count" "$(wc -l < "$EV" | tr -d ' ')" "$LINES"
check "no temp files stay behind" "$(ls -A "$VAULT/_career-log/evidence")" "2026-11.ndjson"

V2="$TMP/vault2"; mkdir -p "$V2/_career-log"
OUT4="$(MERLIN_REPO_BASE="$REPOS" MERLIN_VAULT="$V2" MERLIN_GH_ORG= "$COLLECT" --since 2025-01-01 --until 2025-01-31)"
check "empty range reports zero" "$OUT4" "evidence: 0 new"
check "empty range creates no evidence dir" "$([[ -e "$V2/_career-log/evidence" ]] && echo yes || echo no)" "no"

B="$TMP/repos3"; V3="$TMP/vault3"
mkdir -p "$B/good" "$B/bad/.git" "$V3/_career-log"
git -C "$B/good" init -q -b main
git -C "$B/good" config user.name "Tim Hildebrandt"
git -C "$B/good" config user.email "tim@example.com"
GIT_AUTHOR_DATE="2026-11-10T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-10T10:00:00+01:00" \
  git -C "$B/good" commit -q --allow-empty -m "$(printf 'perf: x\n\nCut errors by 40 %%\n')"
set +e
OUT5="$(MERLIN_REPO_BASE="$B" MERLIN_VAULT="$V3" MERLIN_GH_ORG= "$COLLECT" --since 2026-11-01 2>/dev/null)"
RC=$?
set -e
check "failing repo gives exit 1" "$RC" "1"
check "good repo is written despite broken sibling" "$(jq -r .quote "$V3/_career-log/evidence/2026-11.ndjson")" "Cut errors by 40 %"
contains "stdout still reports the count" "$OUT5" "evidence: 1 new"

set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$V3" "$COLLECT" >/dev/null 2>&1; RC=$?; set -e
check "missing --since is a usage error" "$RC" "2"

echo; echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
