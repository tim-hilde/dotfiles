#!/usr/bin/env bash
set -euo pipefail

# Extracts metric quotes verbatim from commit messages and project docs into
# $MERLIN_VAULT/_career-log/evidence/YYYY-MM.ndjson. Deterministic, no LLM.
# Usage: evidence-collect.sh [--since YYYY-MM-DD] [--until YYYY-MM-DD]
# Without --since the search starts 60 days before the last successful default
# run (evidence/.last-run), so a pause of any length is caught up. Only a run
# without --since and --until moves that date; backfills never do.

MERLIN_REPO_BASE="${MERLIN_REPO_BASE:-/Users/tim/code/Merlin}"
MERLIN_VAULT="${MERLIN_VAULT:-/Users/tim/Zettelkasten}"
MERLIN_AUTHOR="${MERLIN_AUTHOR:-Tim}"
MERLIN_GH_LOGIN="${MERLIN_GH_LOGIN:-tim-hilde}"
# no ":" here: an explicitly empty MERLIN_GH_ORG disables the pull request part
MERLIN_GH_ORG="${MERLIN_GH_ORG-Merlin-Digital-Solutions}"
EVIDENCE_DIR="$MERLIN_VAULT/_career-log/evidence"
LAST_RUN_FILE="$EVIDENCE_DIR/.last-run"

source "$(dirname "${BASH_SOURCE[0]}")/integration-ref.sh"

usage() { echo "usage: evidence-collect.sh [--since YYYY-MM-DD] [--until YYYY-MM-DD]" >&2; exit 2; }

since=""; until=""; since_given=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --since) since="${2:-}"; since_given=1; shift 2 || usage ;;
    --until) until="${2:-}"; shift 2 || usage ;;
    *) usage ;;
  esac
done
(( ! since_given )) || [[ -n "$since" ]] || usage

run_day="$(date +%Y-%m-%d)"
default_run=0
[[ -z "$since" && -z "$until" ]] && default_run=1
if [[ -z "$since" ]]; then
  base="$run_day"
  if [[ -f "$LAST_RUN_FILE" ]]; then
    last_run="$(< "$LAST_RUN_FILE")"
    if [[ "$last_run" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -j -f %Y-%m-%d "$last_run" +%s >/dev/null 2>&1; then base="$last_run"
    else echo "merlin-cv-tracker: warning: ignoring malformed $LAST_RUN_FILE" >&2; fi
  fi
  since="$(date -j -f %Y-%m-%d "$base" -v-60d +%Y-%m-%d)"
fi

git_range=(--since="$since 00:00:00")
[[ -n "$until" ]] && git_range+=(--until="$until 23:59:59")

shopt -s nocasematch

NUM='[0-9]+([.,][0-9]+)?'
METRIC_RES=(
  "(^|[^[:alnum:]])$NUM ?(%|prozent|percent|ms|seconds|sekunden)($|[^[:alnum:]])"
  "(^|[^[:alnum:]])$NUM (of|von) $NUM($|[^[:alnum:]])"
  "(^|[^[:alnum:]])(from|von) $NUM[[:space:]]*[[:alpha:]%]*[[:space:]]+(to|auf) $NUM($|[^[:alnum:]])"
)

has_metric() {
  local re
  for re in "${METRIC_RES[@]}"; do
    [[ "$1" =~ $re ]] && return 0
  done
  return 1
}

# Reads text on stdin, prints one quote per line: every sentence of an unwrapped
# paragraph (hard-wrapped lines are joined; list items, table rows, headings and
# quotes stay separate units) that matches a metric pattern. With perline=1 every
# line is its own unit (GitHub renders single newlines in PR descriptions as breaks).
SENTENCES_AWK='
function trim(s) { gsub(/^[ \t]+/, "", s); gsub(/[ \t]+$/, "", s); return s }
function flush(   s) {
  s = blk; blk = ""
  while (match(s, /[.!?][ \t]+/)) { print trim(substr(s, 1, RSTART)); s = substr(s, RSTART + RLENGTH) }
  print trim(s)
}
{
  gsub(/\r/, "")
  if ($0 ~ /^[ \t]*$/) { flush(); next }
  if (perline || $0 ~ /^[ \t]*([-*+] |[0-9]+\. |\||#|>)/) flush()
  blk = (blk == "" ? trim($0) : blk " " trim($0))
}
END { flush() }
'

# Prints the file as of a commit with every line not written by MERLIN_AUTHOR
# blanked out (line positions stay, so paragraph breaks survive).
own_lines() { # dir hash path
  git -C "$1" blame --line-porcelain "$2" -- "$3" | AUTHOR_RE="$MERLIN_AUTHOR" awk '
    /^author / { who = substr($0, 8) }
    /^author-mail / { who = who " " substr($0, 13) }
    /^\t/ { print (who ~ ENVIRON["AUTHOR_RE"]) ? substr($0, 2) : "" }'
}

extract_quotes() { # [perline]
  local sentence
  while IFS= read -r sentence; do
    has_metric "$sentence" && printf '%s\n' "$sentence"
  done < <(awk -v perline="${1:-0}" "$SENTENCES_AWK")
  return 0
}

sha256() { printf '%s' "$1" | shasum -a 256 | cut -d' ' -f1; }

declare -A known_ids=()
if [[ -d "$EVIDENCE_DIR" ]]; then
  shopt -s nullglob
  files=("$EVIDENCE_DIR"/*.ndjson)
  shopt -u nullglob
  if (( ${#files[@]} > 0 )); then
    while IFS= read -r id; do known_ids["$id"]=1; done < <(jq -r '.id' "${files[@]}")
  fi
fi

# Prints "<month>\t<record>" for a quote that is not known yet. "hashes" is
# space separated; pr_version and collected_at are set for pull request records only.
emit() { # repo kind ref date month hashes quote [pr_version collected_at]
  local repo="$1" kind="$2" ref="$3" date="$4" month="$5" hashes="$6" quote="$7" pr_version="${8:-}" collected_at="${9:-}" id
  id="ev-$(sha256 "$repo|$kind|$ref${pr_version:+|$pr_version}|$quote" | cut -c1-10)"
  [[ -n "${known_ids[$id]:-}" ]] && return 0
  known_ids["$id"]=1
  printf '%s\t' "$month"
  jq -c -n --arg id "$id" --arg repo "$repo" --arg kind "$kind" --arg ref "$ref" \
    --arg date "$date" --arg hashes "$hashes" --arg quote "$quote" --arg quote_sha "$(sha256 "$quote")" \
    --arg pr_version "$pr_version" --arg collected_at "$collected_at" \
    '{id:$id, repo:$repo, kind:$kind, ref:$ref, date:$date, commits:($hashes|split(" ")), quote:$quote, quote_sha:$quote_sha}
     + (if $pr_version != "" then {pr_version:$pr_version, collected_at:$collected_at} else {} end)'
}

DOC_PATH_RE='^docs/(.*/)?(research|specs|evals|eval|adr|decisions)/.+|(^|/)CHANGELOG[^/]*$'
US=$'\x1f'

collect_commits() { # repo dir
  local repo="$1" d="$2" refs listing rec hash iso month msg quote
  mapfile -t refs < <(integration_refs "$d")
  listing="$(mktemp)"
  git -C "$d" log --no-merges --author="$MERLIN_AUTHOR" "${git_range[@]}" -z \
    --date=format-local:%Y-%m --pretty=format:"%H%x1f%cI%x1f%cd%x1f%B" "${refs[@]}" -- > "$listing" || { rm -f "$listing"; return 1; }
  while IFS= read -r -d '' rec || [[ -n "$rec" ]]; do
    hash="${rec%%"$US"*}"; rec="${rec#*"$US"}"
    iso="${rec%%"$US"*}"; rec="${rec#*"$US"}"
    month="${rec%%"$US"*}"; msg="${rec#*"$US"}"
    while IFS= read -r quote; do
      emit "$repo" commit "${hash:0:7}" "$iso" "$month" "$hash" "$quote"
    done < <(extract_quotes <<< "$msg")
  done < "$listing"
  rm -f "$listing"
}

collect_docs() { # repo dir
  local repo="$1" d="$2" refs listing line hash iso month path content quote
  local -A newest=()
  mapfile -t refs < <(integration_refs "$d")
  listing="$(mktemp)"
  git -C "$d" -c core.quotepath=off log --no-merges --author="$MERLIN_AUTHOR" "${git_range[@]}" \
    --diff-filter=AM --name-only --date=format-local:%Y-%m --pretty=format:$'\x01%H\x1f%cI\x1f%cd' "${refs[@]}" -- > "$listing" || { rm -f "$listing"; return 1; }
  while IFS= read -r line; do
    if [[ "$line" == $'\x01'* ]]; then
      line="${line#$'\x01'}"
      hash="${line%%"$US"*}"; line="${line#*"$US"}"
      iso="${line%%"$US"*}"; month="${line#*"$US"}"
      continue
    fi
    path="$line"
    [[ -z "$path" || ! "$path" =~ $DOC_PATH_RE ]] && continue
    [[ -n "${newest["$path"]:-}" ]] && continue
    newest["$path"]="$hash$US$iso$US$month"
  done < "$listing"
  rm -f "$listing"

  local info
  for path in "${!newest[@]}"; do
    info="${newest["$path"]}"
    hash="${info%%"$US"*}"; info="${info#*"$US"}"
    iso="${info%%"$US"*}"; month="${info#*"$US"}"
    if ! content="$(own_lines "$d" "$hash" "$path" 2>/dev/null | tr -d '\0')"; then
      echo "merlin-cv-tracker: warning: git blame failed for $repo $hash $path" >&2
      continue
    fi
    while IFS= read -r quote; do
      emit "$repo" doc "$path@${hash:0:7}" "$iso" "$month" "$hash" "$quote"
    done < <(extract_quotes <<< "$content")
  done
}

PR_QUERY='query($owner:String!,$name:String!,$cursor:String){repository(owner:$owner,name:$name){pullRequests(states:MERGED,orderBy:{field:UPDATED_AT,direction:DESC},first:50,after:$cursor){nodes{number title body headRefName mergedAt updatedAt author{login} mergeCommit{oid} commits(first:100){nodes{commit{oid}}}} pageInfo{hasNextPage endCursor}}}}'

# jq programs below compare local calendar days, so --since/--until and the
# month of a record follow the machine's time zone like the git log range does.
PR_SELECT_JQ='
.data.repository.pullRequests.nodes[]
| select(.author.login == $login and .mergedAt != null)
| select(.headRefName | IN("staging", "dev", "main") | not)
| (.mergedAt | fromdateiso8601 | localtime) as $t
| ($t | strftime("%Y-%m-%d")) as $day
| select($day >= $since and ($until == "" or $day <= $until))
| {number, title: (.title | gsub("\r"; "")), body: ((.body // "") | gsub("\r"; "")), mergedAt,
   month: ($t | strftime("%Y-%m")),
   commits: ([.commits.nodes[].commit.oid, .mergeCommit.oid] | map(select(. != null)))}'

# Prints the cursor of the next page, or nothing when paging can stop: this was
# the last page or its last PR (pages are sorted by updatedAt) predates --since.
PR_NEXT_JQ='
.data.repository.pullRequests as $p
| if $p.pageInfo.hasNextPage and ($p.nodes | length) > 0
     and ($p.nodes | last | .updatedAt | fromdateiso8601 | localtime | strftime("%Y-%m-%d")) >= $since
  then $p.pageInfo.endCursor else empty end'

gh_graphql() { # owner name cursor
  local args=(-f "query=$PR_QUERY" -f "owner=$1" -f "name=$2") attempt out
  [[ -n "$3" ]] && args+=(-f "cursor=$3")
  for attempt in 1 2; do
    out="$(gh api graphql "${args[@]}")" && { printf '%s\n' "$out"; return 0; }
    (( attempt == 1 )) && sleep 5
  done
  return 1
}

collect_prs() { # repo dir
  local repo="$1" d="$2" url owner name cursor="" page selected pr number title month merged_at hashes pr_version quote
  url="$(git -C "$d" remote get-url origin 2>/dev/null)" || { echo "merlin-cv-tracker: $repo has no origin remote, skipping pull requests" >&2; return 0; }
  url="${url%/}"; url="${url%.git}"
  if [[ "$url" =~ ^git@github\.com:([^/]+)/([^/]+)$ || "$url" =~ ^https://github\.com/([^/]+)/([^/]+)$ ]]; then
    owner="${BASH_REMATCH[1]}"; name="${BASH_REMATCH[2]}"
  else
    echo "merlin-cv-tracker: $repo origin $url is not a GitHub URL, skipping pull requests" >&2; return 0
  fi
  if [[ "$owner" != "$MERLIN_GH_ORG" ]]; then
    echo "merlin-cv-tracker: $repo belongs to $owner, not $MERLIN_GH_ORG, skipping pull requests" >&2; return 0
  fi

  while :; do
    page="$(gh_graphql "$owner" "$name" "$cursor")" || return 1
    jq -e '.data.repository.pullRequests.nodes' >/dev/null <<< "$page" || return 1
    selected="$(jq -c --arg login "$MERLIN_GH_LOGIN" --arg since "$since" --arg until "$until" "$PR_SELECT_JQ" <<< "$page")" || return 1
    while IFS= read -r pr; do
      [[ -n "$pr" ]] || continue
      number="$(jq -r .number <<< "$pr")"
      title="$(jq -r .title <<< "$pr")"
      month="$(jq -r .month <<< "$pr")"
      merged_at="$(jq -r .mergedAt <<< "$pr")"
      hashes="$(jq -r '.commits | join(" ")' <<< "$pr")"
      pr_version="$(jq -j '.title + "\n" + .body' <<< "$pr" | shasum -a 256 | cut -d' ' -f1)"
      emit "$repo" pr-title "PR#$number" "$merged_at" "$month" "$hashes" "$title" "$pr_version" "$collected_at"
      while IFS= read -r quote; do
        emit "$repo" pr "PR#$number" "$merged_at" "$month" "$hashes" "$quote" "$pr_version" "$collected_at"
      done < <(jq -j .body <<< "$pr" | extract_quotes 1)
    done <<< "$selected"
    cursor="$(jq -r --arg since "$since" "$PR_NEXT_JQ" <<< "$page")" || return 1
    [[ -n "$cursor" ]] || break
  done
}

collected_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
failed=0
collect_all() {
  local d repo
  for d in "$MERLIN_REPO_BASE"/*/; do
    [[ -d "$d/.git" ]] || continue
    repo="$(basename "$d")"
    if ! { collect_commits "$repo" "$d" && collect_docs "$repo" "$d" && { [[ -z "$MERLIN_GH_ORG" ]] || collect_prs "$repo" "$d"; }; }; then
      echo "merlin-cv-tracker: skipped repo $repo after error" >&2
      failed=1
    fi
  done
}

staged="$(mktemp)"
trap 'rm -f "$staged"' EXIT
collect_all > "$staged"

new_count="$(wc -l < "$staged" | tr -d ' ')"
if (( new_count > 0 )); then
  mkdir -p "$EVIDENCE_DIR"
  while IFS= read -r month; do
    target="$EVIDENCE_DIR/$month.ndjson"
    tmp="$(mktemp "$EVIDENCE_DIR/.$month.XXXXXX")"
    [[ -f "$target" ]] && cat "$target" > "$tmp"
    awk -F'\t' -v m="$month" '$1 == m { sub(/^[^\t]*\t/, ""); print }' "$staged" >> "$tmp"
    mv "$tmp" "$target"
  done < <(cut -f1 "$staged" | sort -u)
fi

if (( default_run && ! failed )); then
  mkdir -p "$EVIDENCE_DIR"
  tmp="$(mktemp "$EVIDENCE_DIR/.last-run.XXXXXX")"
  echo "$run_day" > "$tmp"
  mv "$tmp" "$LAST_RUN_FILE"
fi

echo "evidence: $new_count new"
exit "$failed"
