#!/usr/bin/env bash
set -euo pipefail

# Links the captured units of a monthly log note to evidence records by commit hash. Deterministic, no LLM.
# Usage: evidence-join.sh --month YYYY-MM
# Prints one NDJSON line per unit {month,day,repo,title,hashes,evidence}, then {month,unlinked}.
# Exit 0 ok, 2 usage error or missing monthly note.

MERLIN_VAULT="${MERLIN_VAULT:-/Users/tim/Zettelkasten}"
usage() { echo "usage: evidence-join.sh --month YYYY-MM" >&2; exit 2; }

month=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --month) month="${2:-}"; shift 2 || usage ;;
    *) usage ;;
  esac
done
[[ "$month" =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]] || usage

note="$MERLIN_VAULT/_career-log/$month Commit-Log.md"
[[ -f "$note" ]] || { echo "evidence-join.sh: no monthly note $note" >&2; exit 2; }

shopt -s nullglob
evidence_files=("$MERLIN_VAULT"/_career-log/evidence/*.ndjson)
evidence_json() { if ((${#evidence_files[@]})); then cat "${evidence_files[@]}"; fi; }

JQ_PROGRAM="$(cat <<'JQ'
def local_month:
  if test("^\\d{4}-\\d{2}-\\d{2}$") then .[:7]
  else
    capture("^(?<t>\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2})(?<z>Z|[+-]\\d{2}:\\d{2})$") as $c
    | (if $c.z == "Z" then 0
       else (($c.z[1:3] | tonumber) * 3600 + ($c.z[4:6] | tonumber) * 60) * (if $c.z[:1] == "-" then -1 else 1 end) end) as $offset
    | ((($c.t + "Z") | fromdateiso8601) - $offset) | localtime | strftime("%Y-%m")
  end;

def raw_line: "^> - `(?<r>[^`]+)` `(?<h>[0-9a-f]{7,})` ";

(split("\n") | map(sub("\r$"; ""))
 | reduce .[] as $line ({day: null, units: []};
     if ($line | test("^## \\d{4}-\\d{2}-\\d{2}\\s*$")) then .day = $line[3:13]
     elif ($line | test("^### ")) then
       ([$line | capture("^### (?<title>.*?)\\s+\\((?<repo>[^()]*)\\)\\s*$")][0]
          // {title: ($line[4:] | sub("\\s+$"; "")), repo: ""}) as $h
       | .units += [{month: $month, day: .day, repo: $h.repo, title: $h.title, hashes: [], pairs: []}]
     elif (($line | test(raw_line)) and (.units | length) > 0) then
       ($line | capture(raw_line)) as $c
       | .units[-1].hashes += [$c.h[:7]]
       | .units[-1].pairs += [[$c.r, $c.h[:7]]]
     else . end)
 | .units | map(.hashes |= unique)) as $units
| ($ev
   | map(select(has("pr_version")))
   | group_by([.repo, .ref])
   | map(max_by(.collected_at // "") | {key: (.repo + "|" + .ref), value: .pr_version})
   | from_entries) as $latest
| ($ev | map(select((has("pr_version") | not) or .pr_version == $latest[.repo + "|" + .ref]))
        | map(. + {prefixes: [.commits[] | .[:7]]})) as $records
| ($units | map(. as $u
    | $u | del(.pairs) | . + {evidence: ([$records[] | select(. as $r | any(.prefixes[]; . as $p | $u.pairs | index([[$r.repo, $p]]) != null)) | .id] | unique)})) as $joined
| ($joined | map(.evidence[]) | unique) as $linked
| $joined[],
  {month: $month, unlinked: ([$records[] | select((.date | local_month) == $month and (.id | IN($linked[]) | not)) | .id] | unique)}
JQ
)"

jq -R -s -c --arg month "$month" --slurpfile ev <(evidence_json) "$JQ_PROGRAM" "$note"
