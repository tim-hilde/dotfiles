#!/usr/bin/env bash
set -euo pipefail

# Extracts metric quotes verbatim from commit messages and project docs into
# $MERLIN_VAULT/_career-log/evidence/YYYY-MM.ndjson. Deterministic, no LLM.
# Usage: evidence-collect.sh --since YYYY-MM-DD [--until YYYY-MM-DD]

MERLIN_REPO_BASE="${MERLIN_REPO_BASE:-/Users/tim/code/Merlin}"
MERLIN_VAULT="${MERLIN_VAULT:-/Users/tim/Zettelkasten}"
MERLIN_AUTHOR="${MERLIN_AUTHOR:-Tim}"
EVIDENCE_DIR="$MERLIN_VAULT/_career-log/evidence"

source "$(dirname "${BASH_SOURCE[0]}")/integration-ref.sh"

since=""; until=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --since) since="${2:-}"; shift 2 ;;
    --until) until="${2:-}"; shift 2 ;;
    *) echo "usage: evidence-collect.sh --since YYYY-MM-DD [--until YYYY-MM-DD]" >&2; exit 2 ;;
  esac
done
if [[ -z "$since" ]]; then
  echo "usage: evidence-collect.sh --since YYYY-MM-DD [--until YYYY-MM-DD]" >&2
  exit 2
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
# quotes stay separate units) that matches a metric pattern.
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
  if ($0 ~ /^[ \t]*([-*+] |[0-9]+\. |\||#|>)/) flush()
  blk = (blk == "" ? trim($0) : blk " " trim($0))
}
END { flush() }
'

extract_quotes() {
  local sentence
  while IFS= read -r sentence; do
    has_metric "$sentence" && printf '%s\n' "$sentence"
  done < <(awk "$SENTENCES_AWK")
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

# Prints "<month>\t<record>" for a quote that is not known yet.
emit() { # repo kind ref date month hash quote
  local repo="$1" kind="$2" ref="$3" date="$4" month="$5" hash="$6" quote="$7" id
  id="ev-$(sha256 "$repo|$kind|$ref|$quote" | cut -c1-10)"
  [[ -n "${known_ids[$id]:-}" ]] && return 0
  known_ids["$id"]=1
  printf '%s\t' "$month"
  jq -c -n --arg id "$id" --arg repo "$repo" --arg kind "$kind" --arg ref "$ref" \
    --arg date "$date" --arg hash "$hash" --arg quote "$quote" --arg quote_sha "$(sha256 "$quote")" \
    '{id:$id, repo:$repo, kind:$kind, ref:$ref, date:$date, commits:[$hash], quote:$quote, quote_sha:$quote_sha}'
}

DOC_PATH_RE='^docs/(.*/)?(research|specs|evals|eval|adr|decisions)/.+|(^|/)CHANGELOG[^/]*$'
US=$'\x1f'

collect_commits() { # repo dir
  local repo="$1" d="$2" ref listing rec hash iso month msg quote
  ref="$(integration_ref "$d")"
  listing="$(mktemp)"
  git -C "$d" log --no-merges --author="$MERLIN_AUTHOR" "${git_range[@]}" -z \
    --date=format-local:%Y-%m --pretty=format:"%H%x1f%cI%x1f%cd%x1f%B" "$ref" -- > "$listing" || { rm -f "$listing"; return 1; }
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
  local repo="$1" d="$2" ref listing line hash iso month path content quote
  local -A newest=()
  ref="$(integration_ref "$d")"
  listing="$(mktemp)"
  git -C "$d" -c core.quotepath=off log --no-merges --author="$MERLIN_AUTHOR" "${git_range[@]}" \
    --diff-filter=AM --name-only --date=format-local:%Y-%m --pretty=format:$'\x01%H\x1f%cI\x1f%cd' "$ref" -- > "$listing" || { rm -f "$listing"; return 1; }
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
    content="$(git -C "$d" show "$hash:$path" 2>/dev/null | tr -d '\0')" || continue
    while IFS= read -r quote; do
      emit "$repo" doc "$path@${hash:0:7}" "$iso" "$month" "$hash" "$quote"
    done < <(extract_quotes <<< "$content")
  done
}

failed=0
collect_all() {
  local d repo
  for d in "$MERLIN_REPO_BASE"/*/; do
    [[ -d "$d/.git" ]] || continue
    repo="$(basename "$d")"
    if ! { collect_commits "$repo" "$d" && collect_docs "$repo" "$d"; }; then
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

echo "evidence: $new_count new"
exit "$failed"
