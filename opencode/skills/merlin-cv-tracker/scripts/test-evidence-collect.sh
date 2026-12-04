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

set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$V3" "$COLLECT" --bogus >/dev/null 2>&1; RC=$?; set -e
check "an unknown option is a usage error" "$RC" "2"

G="$TMP/repos6"; V6="$TMP/vault6"; mkdir -p "$G/split" "$V6/_career-log"
git -C "$G/split" init -q -b main
git -C "$G/split" config user.name "Tim Hildebrandt"
git -C "$G/split" config user.email "tim@example.com"
GIT_AUTHOR_DATE="2026-11-08T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-08T10:00:00+01:00" \
  git -C "$G/split" commit -q --allow-empty -m "$(printf 'perf: on dev\n\nCut errors by 10 %%\n')"
git -C "$G/split" update-ref refs/remotes/origin/dev HEAD
GIT_AUTHOR_DATE="2026-11-09T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-09T10:00:00+01:00" \
  git -C "$G/split" commit -q --allow-empty -m "$(printf 'perf: on main\n\nCut errors by 20 %%\n')"
git -C "$G/split" update-ref refs/remotes/origin/main HEAD
git -C "$G/split" checkout -q -b feat/q
GIT_AUTHOR_DATE="2026-11-11T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-11T10:00:00+01:00" \
  git -C "$G/split" commit -q --allow-empty -m "$(printf 'perf: wip\n\nCut errors by 30 %%\n')"
MERLIN_REPO_BASE="$G" MERLIN_VAULT="$V6" MERLIN_GH_ORG= "$COLLECT" --since 2026-11-01 >/dev/null
QS="$(jq -r .quote "$V6/_career-log/evidence/2026-11.ndjson" | sort | tr '\n' ',')"
check "quote from origin/main is collected next to a stale origin/dev" "$QS" "Cut errors by 10 %,Cut errors by 20 %,"

set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$V3" "$COLLECT" --since >/dev/null 2>&1; RC=$?; set -e
check "--since without a value is a usage error" "$RC" "2"
set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$V3" "$COLLECT" --since 2026-11-01 --until >/dev/null 2>&1; RC=$?; set -e
check "--until without a value is a usage error" "$RC" "2"

PR_BASE="$TMP/repos4"; PR_VAULT="$TMP/vault4"; FX="$TMP/fx"; mkdir -p "$TMP/bin" "$FX" "$PR_VAULT/_career-log"
for name in good plain foreign bad flaky broken release; do
  mkdir -p "$PR_BASE/$name"
  git -C "$PR_BASE/$name" init -q -b main
  git -C "$PR_BASE/$name" config user.name "Tim Hildebrandt"
  git -C "$PR_BASE/$name" config user.email "tim@example.com"
  GIT_AUTHOR_DATE="2026-11-10T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-10T10:00:00+01:00" \
    git -C "$PR_BASE/$name" commit -q --allow-empty -m "chore: init"
done
git -C "$PR_BASE/good" remote add origin git@github.com:Merlin-Digital-Solutions/good.git
git -C "$PR_BASE/plain" remote add origin https://github.com/Merlin-Digital-Solutions/plain
git -C "$PR_BASE/foreign" remote add origin git@github.com:someone-else/foreign.git
git -C "$PR_BASE/bad" remote add origin git@github.com:Merlin-Digital-Solutions/bad.git
git -C "$PR_BASE/flaky" remote add origin git@github.com:Merlin-Digital-Solutions/flaky.git
git -C "$PR_BASE/broken" remote add origin git@github.com:Merlin-Digital-Solutions/broken.git
git -C "$PR_BASE/release" remote add origin git@github.com:Merlin-Digital-Solutions/release.git

cat > "$TMP/bin/gh" <<'FAKE'
#!/usr/bin/env bash
name=""; cursor=""
for a in "$@"; do
  case "$a" in name=*) name="${a#name=}" ;; cursor=*) cursor="${a#cursor=}" ;; esac
done
echo "$1 $2 name=$name cursor=$cursor" >> "$GH_CALLS"
[[ "$name" == bad ]] && { echo "gh: HTTP 502" >&2; exit 1; }
if [[ "$name" == flaky && ! -e "$GH_FIXTURES/flaky.failed" ]]; then
  touch "$GH_FIXTURES/flaky.failed"
  echo '{"data":{"repository":{"pullRequests":{"nodes":[{"number":99,"title":"Partial","body":"Errors fell by 99 %","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}},"errors":[{"message":"boom"}]}'
  exit 1
fi
cat "$GH_FIXTURES/$name.${cursor:-first}.json" || exit 1
FAKE
chmod +x "$TMP/bin/gh"

cat > "$FX/good.first.json" <<'JSON'
{"data":{"repository":{"pullRequests":{"nodes":[
 {"number":12,"title":"Add street lookup","body":"Street recognition rises from 75.4 % to 91.8 %\r\nNo numbers here","mergedAt":"2026-11-10T09:00:00Z","updatedAt":"2026-11-10T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":{"oid":"aaaa000000000000000000000000000000000012"},"commits":{"nodes":[{"commit":{"oid":"c100000000000000000000000000000000000001"}},{"commit":{"oid":"c200000000000000000000000000000000000002"}}]}},
 {"number":14,"title":"Foreign work","body":"Latency fell from 800 ms to 400 ms","mergedAt":"2026-11-09T09:00:00Z","updatedAt":"2026-11-09T09:00:00Z","author":{"login":"someone"},"mergeCommit":{"oid":"bbbb000000000000000000000000000000000014"},"commits":{"nodes":[]}},
 {"number":15,"title":"Late night merge","body":null,"mergedAt":"2026-11-30T23:30:00Z","updatedAt":"2026-11-08T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[{"commit":{"oid":"c300000000000000000000000000000000000003"}}]}}
],"pageInfo":{"hasNextPage":true,"endCursor":"c1"}}}}}
JSON
cat > "$FX/good.c1.json" <<'JSON'
{"data":{"repository":{"pullRequests":{"nodes":[
 {"number":13,"title":"Old work","body":"Errors fell by 40 %","mergedAt":"2026-10-10T09:00:00Z","updatedAt":"2026-10-15T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":{"oid":"cccc000000000000000000000000000000000013"},"commits":{"nodes":[]}}
],"pageInfo":{"hasNextPage":true,"endCursor":"c2"}}}}}
JSON
echo '{"data":{"repository":{"pullRequests":{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}' > "$FX/plain.first.json"
cat > "$FX/flaky.first.json" <<'JSON'
{"data":{"repository":{"pullRequests":{"nodes":[
 {"number":20,"title":"Tune cache","body":"Latency fell from 900 ms to 450 ms","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}}
],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}
JSON
cat > "$FX/broken.first.json" <<'JSON'
{"data":{"repository":{"pullRequests":{"nodes":[
 {"number":30,"title":"Fine PR","body":"Errors fell by 40 %","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}},
 {"number":31,"title":"Malformed PR","body":"Errors fell by 50 %","mergedAt":"2026-11-13T09:00:00Z","updatedAt":"2026-11-13T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":null}
],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}
JSON

cat > "$FX/release.first.json" <<'JSON'
{"data":{"repository":{"pullRequests":{"nodes":[
 {"number":40,"title":"Release staging","body":"Errors fell by 40 %","headRefName":"staging","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}},
 {"number":41,"title":"Release dev","body":"Errors fell by 41 %","headRefName":"dev","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}},
 {"number":42,"title":"Release main","body":"Errors fell by 42 %","headRefName":"main","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}},
 {"number":43,"title":"Feature work","body":"Errors fell by 43 %","headRefName":"feat/x","mergedAt":"2026-11-12T09:00:00Z","updatedAt":"2026-11-12T09:00:00Z","author":{"login":"tim-hilde"},"mergeCommit":null,"commits":{"nodes":[]}}
],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}
JSON

GH_CALLS="$TMP/gh-calls"; : > "$GH_CALLS"
run_pr() {
  PATH="$TMP/bin:$PATH" GH_CALLS="$GH_CALLS" GH_FIXTURES="$FX" MERLIN_REPO_BASE="$PR_BASE" MERLIN_VAULT="$PR_VAULT" \
    MERLIN_GH_ORG=Merlin-Digital-Solutions MERLIN_GH_LOGIN=tim-hilde "$COLLECT" "$@"
}
set +e
OUT6="$(run_pr --since 2026-11-01 --until 2026-12-01 2>"$TMP/pr-stderr")"
RC=$?
set -e
PE="$PR_VAULT/_career-log/evidence/2026-11.ndjson"
PD="$PR_VAULT/_career-log/evidence/2026-12.ndjson"
P() { jq -r "$1" "$PE"; }
PRQ="Street recognition rises from 75.4 % to 91.8 %"
check "failing gh repo gives exit 1" "$RC" "1"
contains "stderr names the failing repo" "$(cat "$TMP/pr-stderr")" "bad"
contains "stderr names the repo with a malformed page" "$(cat "$TMP/pr-stderr")" "broken"
check "malformed page writes no record of that repo" "$(P 'select(.repo=="broken") | .ref' | wc -l | tr -d ' ')" "0"
check "stdout of a failed first attempt is discarded, the retry's page is used" "$(P 'select(.repo=="flaky") | .ref + " " + .kind' | sort | tr '\n' ',')" "PR#20 pr,PR#20 pr-title,"
check "flaky repo is queried twice" "$(grep -c 'name=flaky ' "$GH_CALLS")" "2"
contains "stderr has an info line for the foreign owner" "$(cat "$TMP/pr-stderr")" "foreign"
check "pr body line is its own pr record, no CR, next line not joined" "$(P 'select(.kind=="pr" and .ref=="PR#12") | .quote')" "$PRQ"
check "pr title is a pr-title record" "$(P 'select(.kind=="pr-title" and .ref=="PR#12") | .quote')" "Add street lookup"
check "pr record carries all commit oids and the merge oid" \
  "$(P 'select(.kind=="pr" and .ref=="PR#12") | .commits | join(",")')" \
  "c100000000000000000000000000000000000001,c200000000000000000000000000000000000002,aaaa000000000000000000000000000000000012"
check "pr record repo is the folder name and date is mergedAt" "$(P 'select(.repo=="good" and .kind=="pr") | .repo + " " + .date')" "good 2026-11-10T09:00:00Z"
check "pr record has pr_version and collected_at" "$(P 'select(.repo=="good" and .kind=="pr") | keys | join(",")')" "collected_at,commits,date,id,kind,pr_version,quote,quote_sha,ref,repo"
PV1="$(printf 'Add street lookup\nStreet recognition rises from 75.4 %% to 91.8 %%\nNo numbers here' | shasum -a 256 | cut -d' ' -f1)"
check "pr_version is sha256 of title, newline, body without CR" "$(P 'select(.repo=="good" and .kind=="pr") | .pr_version')" "$PV1"
check "collected_at is ISO UTC" "$(P 'select(.repo=="good" and .kind=="pr") | .collected_at' | grep -cE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$')" "1"
check "pr id includes pr_version" "$(P 'select(.repo=="good" and .kind=="pr") | .id')" \
  "ev-$(printf 'good|pr|PR#12|%s|%s' "$PV1" "$PRQ" | shasum -a 256 | cut -c1-10)"
check "pr by someone else is no record" "$(P '.ref' | grep -c 'PR#14' || true)" "0"
check "pr outside the range is no record" "$(P '.ref' | grep -c 'PR#13' || true)" "0"
check "merge at 23:30 UTC lands in the next local month" "$(jq -r 'select(.ref=="PR#15") | .kind + " " + (.commits|join(","))' "$PD")" "pr-title c300000000000000000000000000000000000003"
check "release prs from staging, dev and main yield no records, a feature pr does" "$(P 'select(.repo=="release") | .ref + " " + .kind' | sort | tr '\n' ',')" "PR#43 pr,PR#43 pr-title,"
check "stdout counts new records" "$OUT6" "evidence: 7 new"

check "only api graphql calls" "$(grep -vc '^api graphql ' "$GH_CALLS" || true)" "0"
check "good is queried twice" "$(grep -c 'name=good ' "$GH_CALLS")" "2"
check "third page is never requested" "$(grep -c 'cursor=c2' "$GH_CALLS" || true)" "0"
check "plain is queried by name without .git" "$(grep -c 'name=plain ' "$GH_CALLS")" "1"
check "foreign owner is not queried" "$(grep -c 'name=foreign' "$GH_CALLS" || true)" "0"
check "failing repo is retried exactly once" "$(grep -c 'name=bad ' "$GH_CALLS")" "2"

sed -i.bak 's/No numbers here/Still no numbers here/' "$FX/good.first.json"; rm -f "$FX/good.first.json.bak"
set +e
OUT7="$(run_pr --since 2026-11-01 --until 2026-12-01 2>/dev/null)"
set -e
PV2="$(printf 'Add street lookup\nStreet recognition rises from 75.4 %% to 91.8 %%\nStill no numbers here' | shasum -a 256 | cut -d' ' -f1)"
check "changed body adds title and body records" "$OUT7" "evidence: 2 new"
check "old pr records stay" "$(P 'select(.pr_version=="'"$PV1"'") | .kind' | sort | tr '\n' ' ')" "pr pr-title "
check "new pr records carry the new pr_version" "$(P 'select(.pr_version=="'"$PV2"'") | .kind' | sort | tr '\n' ' ')" "pr pr-title "

W="$TMP/repos5"; V5="$TMP/vault5"; mkdir -p "$W/wrap" "$V5/_career-log"
git -C "$W/wrap" init -q -b main
git -C "$W/wrap" config user.name "Tim Hildebrandt"
git -C "$W/wrap" config user.email "tim@example.com"
GIT_AUTHOR_DATE="2026-11-10T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-10T10:00:00+01:00" \
  git -C "$W/wrap" commit -q --allow-empty -m "$(printf 'fix: same text\n\nStreet recognition rises from 75.4 %% to 91.8 %%\nNo numbers here\n')"
MERLIN_REPO_BASE="$W" MERLIN_VAULT="$V5" MERLIN_GH_ORG= "$COLLECT" --since 2026-11-01 >/dev/null
check "commit body with the same two lines still joins them" \
  "$(jq -r '.quote' "$V5/_career-log/evidence/2026-11.ndjson")" "Street recognition rises from 75.4 % to 91.8 % No numbers here"

D="$TMP/repos6"; V6="$TMP/vault6"; mkdir -p "$D/shared" "$V6/_career-log"
git -C "$D/shared" init -q -b main
git -C "$D/shared" config user.name "Tim Hildebrandt"
git -C "$D/shared" config user.email "tim@example.com"
printf '# Changelog\n\nTim cut latency from 800 ms to 400 ms.\n' > "$D/shared/CHANGELOG.md"
git -C "$D/shared" add CHANGELOG.md
GIT_AUTHOR_DATE="2026-11-10T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-10T10:00:00+01:00" git -C "$D/shared" commit -q -m "docs: changelog"
printf '# Changelog\n\nTim cut latency from 800 ms to 400 ms.\n\nLuke dropped errors by 30 %%.\n' > "$D/shared/CHANGELOG.md"
git -C "$D/shared" add CHANGELOG.md
GIT_AUTHOR_NAME="Luke Colleague" GIT_AUTHOR_EMAIL="luke@example.com" GIT_AUTHOR_DATE="2026-11-11T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-11T10:00:00+01:00" git -C "$D/shared" commit -q -m "docs: more changelog"
printf '# Changelog\n\nTim cut latency from 800 ms to 400 ms.\n\nLuke dropped errors by 30 %%.\n\nTim also shaved 12 %% off startup.\n' > "$D/shared/CHANGELOG.md"
git -C "$D/shared" add CHANGELOG.md
GIT_AUTHOR_DATE="2026-11-12T10:00:00+01:00" GIT_COMMITTER_DATE="2026-11-12T10:00:00+01:00" git -C "$D/shared" commit -q -m "docs: tim again"
MERLIN_REPO_BASE="$D" MERLIN_VAULT="$V6" MERLIN_GH_ORG= "$COLLECT" --since 2026-11-01 >/dev/null
check "doc quotes only the lines Tim wrote" \
  "$(jq -r 'select(.kind=="doc") | .quote' "$V6/_career-log/evidence/2026-11.ndjson" | sort | tr '\n' '|')" \
  "Tim also shaved 12 % off startup.|Tim cut latency from 800 ms to 400 ms.|"

LR_REPOS="$TMP/repos7"; mkdir -p "$LR_REPOS/old"
git -C "$LR_REPOS/old" init -q -b main
git -C "$LR_REPOS/old" config user.name "Tim Hildebrandt"
git -C "$LR_REPOS/old" config user.email "tim@example.com"
D150="$(date -v-150d +%Y-%m-%dT10:00:00%z)"
GIT_AUTHOR_DATE="$D150" GIT_COMMITTER_DATE="$D150" \
  git -C "$LR_REPOS/old" commit -q --allow-empty -m "$(printf 'perf: old\n\nCut errors by 40 %%\n')"
TODAY="$(date +%Y-%m-%d)"
lr_run() { # vault args...
  local v="$1"; shift
  MERLIN_REPO_BASE="$LR_REPOS" MERLIN_VAULT="$v" MERLIN_GH_ORG= "$COLLECT" "$@" 2>/dev/null || true
}

LR_A="$TMP/vault7a"; mkdir -p "$LR_A/_career-log/evidence"
date -v-200d +%Y-%m-%d > "$LR_A/_career-log/evidence/.last-run"
OUT_A="$(lr_run "$LR_A")"
check "default run reaches back 60 days before .last-run" "$OUT_A" "evidence: 1 new"
check "successful default run writes today into .last-run" "$(cat "$LR_A/_career-log/evidence/.last-run")" "$TODAY"
check ".last-run leaves no temp file behind" "$(ls -A "$LR_A/_career-log/evidence" | grep -c 'last-run.' || true)" "0"
LR_B="$TMP/vault7b"; mkdir -p "$LR_B/_career-log"
OUT_B="$(lr_run "$LR_B")"
check "without .last-run the default run reaches back only 60 days" "$OUT_B" "evidence: 0 new"
check "the first successful default run creates .last-run" "$(cat "$LR_B/_career-log/evidence/.last-run")" "$TODAY"
LR_E="$TMP/vault7e"; mkdir -p "$LR_E/_career-log/evidence"
echo 2026-13-45 > "$LR_E/_career-log/evidence/.last-run"
OUT_E="$(lr_run "$LR_E")"
check "an impossible date in .last-run falls back to today minus 60 days" "$OUT_E" "evidence: 0 new"
check "the run after an impossible date rewrites .last-run" "$(cat "$LR_E/_career-log/evidence/.last-run")" "$TODAY"

LR_C="$TMP/vault7c"; mkdir -p "$LR_C/_career-log/evidence"
echo 2026-01-05 > "$LR_C/_career-log/evidence/.last-run"
lr_run "$LR_C" --since 2020-01-01 >/dev/null
check "run with --since leaves .last-run untouched" "$(cat "$LR_C/_career-log/evidence/.last-run")" "2026-01-05"
lr_run "$LR_C" --until 2020-01-01 >/dev/null
check "run with --until leaves .last-run untouched" "$(cat "$LR_C/_career-log/evidence/.last-run")" "2026-01-05"
LR_C2="$TMP/vault7c2"; mkdir -p "$LR_C2/_career-log"
lr_run "$LR_C2" --since 2020-01-01 >/dev/null
check "run with --since does not create .last-run" "$([[ -e "$LR_C2/_career-log/evidence/.last-run" ]] && echo yes || echo no)" "no"

LR_D="$TMP/vault7d"; mkdir -p "$LR_D/_career-log/evidence"
echo 2026-01-05 > "$LR_D/_career-log/evidence/.last-run"
set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$LR_D" MERLIN_GH_ORG= "$COLLECT" >/dev/null 2>&1; RC=$?; set -e
check "default run with a failing repo exits 1" "$RC" "1"
check "failing default run leaves .last-run untouched" "$(cat "$LR_D/_career-log/evidence/.last-run")" "2026-01-05"
LR_D2="$TMP/vault7d2"; mkdir -p "$LR_D2/_career-log"
set +e; MERLIN_REPO_BASE="$B" MERLIN_VAULT="$LR_D2" MERLIN_GH_ORG= "$COLLECT" >/dev/null 2>&1; set -e
check "failing default run does not create .last-run" "$([[ -e "$LR_D2/_career-log/evidence/.last-run" ]] && echo yes || echo no)" "no"

echo; echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
