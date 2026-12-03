#!/usr/bin/env bash
set -euo pipefail

# Checks a CV draft against the rules in the cv-tracker skill. Deterministic, no LLM.
# Usage: cv-lint.sh --profile taetigkeiten|kandidaten <datei>
# Prints one line per violation: <datei>:<zeile>: <regel>: <detail>
# Exit 0 clean, 1 violations, 2 usage error.

MERLIN_VAULT="${MERLIN_VAULT:-/Users/tim/Zettelkasten}"
usage() { echo "usage: cv-lint.sh --profile taetigkeiten|kandidaten <datei>" >&2; exit 2; }

profile=""; file=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) profile="${2:-}"; shift 2 || usage ;;
    -*) usage ;;
    *) if [[ -n "$file" ]]; then usage; fi; file="$1"; shift ;;
  esac
done
[[ "$profile" == taetigkeiten || "$profile" == kandidaten ]] || usage
[[ -n "$file" && -f "$file" ]] || usage

shopt -s nullglob
evidence_files=("$MERLIN_VAULT"/_career-log/evidence/*.ndjson)
context_file="$MERLIN_VAULT/_career-log/Kontext.md"
[[ -f "$context_file" ]] || context_file=/dev/null
evidence_json() { if ((${#evidence_files[@]})); then cat "${evidence_files[@]}"; fi; }

JQ_PROGRAM="$(cat <<'JQ'
def norm: gsub("\u0308"; "") | gsub("ä"; "a");
def strip_markers: gsub("\\[\\^[^\\]]+\\]"; "");

def readings:
  if test(",") then [(gsub("\\."; "") | sub(","; ".") | try tonumber catch empty)]
  elif test("\\.") then
    split(".") as $g
    | if ($g | length) == 2 then
        [($g | join(".") | tonumber)] + (if ($g[1] | length) == 3 then [($g | join("") | tonumber)] else [] end)
      elif ($g[1:] | all(length == 3)) then [($g | join("") | tonumber)]
      else [] end
  else [tonumber] end;

def tokens:
  . as $s
  | [match("\\d+(?:[.,]\\d+)*"; "g")
     | . as $m
     | (if $m.offset > 0 then $s[$m.offset - 1:$m.offset] else "" end) as $p
     | (if $m.offset > 1 then $s[$m.offset - 2:$m.offset - 1] else "" end) as $pp
     | $s[$m.offset + $m.length:] as $rest
     | select(($p | test("^[\\p{L}\\p{N}_]$") | not)
              and (($p == "-" and ($pp | test("^\\p{L}$"))) | not)
              and ($rest[:1] | test("^[\\p{L}_]$") | not))
     | {s: $m.string, r: ($m.string | readings),
        code_volume: ($rest | test("^\\s+(Zeilen|Dateien|Commits|lines|files)(?![\\p{L}\\p{N}_])"; "i"))}];

def matches_any($src):
  . as $b
  | any($src[]; . as $s | any($b.r[]; . as $x | any($s.r[]; . as $y
      | $x == $y or (($y | floor) != $y and ($x | floor) == $x and $x == (($y + 0.5) | floor)))));

def cap($n; $d): {line: $n, rule: "cap", detail: $d};
def is_ergebnis: .t | test("^- Ergebnis:");

. as $raw
| ($raw | split("\n") | map(sub("\r$"; ""))) as $lines
| ($lines | length) as $len
| (if $lines[0] == "---" then ([range(1; $len) | select($lines[.] == "---")][0] // -1) else -1 end) as $fm_end
| ($ctx | tokens) as $ctx_tokens
| ($ev | map(select(has("pr_version")))
    | group_by([.repo, .ref])
    | map(max_by(.collected_at // "") | {key: (.repo + "|" + .ref), value: .pr_version})
    | from_entries) as $latest
| ($ev | map({key: .id, value: (. + {stale: (has("pr_version") and .pr_version != $latest[.repo + "|" + .ref])})})
    | from_entries) as $evmap
| ([range(0; $len) as $i | $lines[$i] as $t
    | {n: ($i + 1), t: $t,
       kind: (if $i <= $fm_end then "fm"
              elif ($t | test("^\\[\\^[^\\]]+\\]:")) then "fn"
              elif ($t | test("^#{1,6}\\s")) then "heading"
              elif ($t | test("^- ")) then "bullet"
              elif ($t | test("^\\s*$")) then "blank"
              else "text" end)}
    | if .kind == "heading" then . + ([.t | capture("^(?<h>#+)\\s+(?<x>.*)$")] | .[0] | {level: (.h | length), text: .x}) else . end]) as $items
| (reduce $items[] as $it ([];
    if $it.kind == "heading" then . + [$it + {bullets: [], texts: []}]
    elif length == 0 then .
    elif $it.kind == "bullet" then .[length - 1].bullets += [$it]
    elif $it.kind == "text" then .[length - 1].texts += [$it]
    else . end)) as $secs
| ($secs | map(select(.level == 2 and .text == "Tech Stack") | .bullets[].n)) as $tech_lines
| (if $profile == "kandidaten" then "^CV-Kandidaten \\(Stand \\d{4}-\\d{2}-\\d{2}\\)$" else null end) as $title_re
| ("Merlin — Tätigkeiten (CV-Synthese)" | norm) as $title_t
| def is_title: .level == 1 and (if $profile == "kandidaten" then (.text | test($title_re)) else ((.text | norm) == $title_t) end);
  def parse_fn:
    ([.t | capture("^\\[\\^(?<label>[^\\]]+)\\]:\\s*(?<rest>.*)$")][0]) as $c
    | ([$c.rest | capture("^„(?<quote>.*)“ — (?<free>.*)\\((?<id>[^()]*)\\)\\s*$")][0]) as $p
    | {n, label: $c.label, parsed: $p};

  ($items | map(select(.kind == "fn") | parse_fn)) as $fns
  | (reduce $fns[] as $f ({}; if has($f.label) then . else . + {($f.label): $f} end)) as $defs

  | ([$fns[] | . as $f | $f.parsed as $p
      | def v($d): {line: $f.n, rule: "footnote", detail: $d};
        if $p == null then v("Zeile folgt nicht dem Format [^label]: „Zitat“ — Text (id)")
        elif ($p.quote | length) == 0 then v("leeres Zitat")
        elif $p.id == "kontext" then (if ($ctx | contains($p.quote)) then empty else v("Zitat steht nicht wörtlich in Kontext.md") end)
        elif ($p.id | test("^ev-[0-9a-f]{10}$") | not) then v("ungültige ID \($p.id)")
        elif $evmap[$p.id] == null then v("unbekannte ID \($p.id)")
        elif $evmap[$p.id].stale then v("ID \($p.id) gehört zu einer veralteten pr_version")
        elif ($evmap[$p.id].quote | contains($p.quote)) then empty
        else v("Zitat steht nicht wörtlich im Beleg \($p.id)") end]) as $fn_violations

  | ([$items[] | select(.kind == "bullet" or .kind == "heading") | . as $it
      | def v($r; $d): {line: $it.n, rule: $r, detail: $d};
        ($it.t | strip_markers) as $x
        | ([$it.t | match("\\[\\^([^\\]]+)\\]"; "g") | .captures[0].string]) as $labels
        | (if $it.kind == "heading" and ($it | is_title) then [] else ($x | tokens) end) as $toks
        | ([$labels[] | $defs[.].parsed.quote // empty | (tokens)[]]) as $own_tokens
        | (
            ($labels[] | select($defs[.] == null) | v("footnote"; "Marker [^\(.)] ohne Definition")),
            (if ($tech_lines | index($it.n)) then empty else
              (if ($x | test("\u0060")) then v("identifier"; "Backtick") else empty end),
              ($x | match("[\\p{L}\\p{N}]+_[\\p{L}\\p{N}_]+"; "g") | v("identifier"; "snake_case: \(.string)")),
              ($x | match("\\b[a-z]{2,}(?:[A-Z][a-z0-9]+)+\\b"; "g") | v("identifier"; "lowerCamelCase: \(.string)"))
            end),
            ($x | match("(?<![\\p{L}\\p{N}_])(?:Lagen|Lage|Recourse|ForwardTask|Outside-Judge|LARP|Rung|Sprosse|Supervisor-Leg|Staff-Leg|System 1|Twins|Flavor|StellenDirectory)(?![\\p{L}\\p{N}_])"; "g")
              | v("jargon"; .string)),
            (if $it.kind == "bullet" then
               ($it.t | sub("^- "; "") | strip_markers | sub("\\s+$"; "") | length) as $l
               | if $l > 220 then v("length"; "\($l) Zeichen, höchstens 220") else empty end
             else empty end),
            ($toks[] | select(.code_volume) | v("code-volume"; .s)),
            ($toks[] | select(.code_volume | not) | select(matches_any($own_tokens + $ctx_tokens) | not)
              | v("number"; "\(.s) steht nicht in den Zitaten dieses Punkts oder in Kontext.md"))
          )]) as $item_violations

  | def capK:
      ($secs | map(select(.level == 2 and .text == "Berufserfahrung: Merlin"))) as $be
      | ($secs | map(select(.level == 2 and .text == "Tech Stack"))) as $tech
      | ($secs | map(select(.level == 2 and .text != "Berufserfahrung: Merlin" and .text != "Tech Stack"))) as $proj
      | [ (if ($secs | length) == 0 or ($secs[0] | is_title | not) then cap($secs[0].n // 1; "Titel „# CV-Kandidaten (Stand YYYY-MM-DD)“ fehlt als erste Überschrift") else empty end),
          (if ($be | length) == 0 then cap(1; "Abschnitt „## Berufserfahrung: Merlin“ fehlt")
           else $be[0]
             | (if (.bullets | length) > 4 then cap(.n; "Berufserfahrung hat \(.bullets | length) Punkte, höchstens 4") else empty end),
               (if any(.bullets[]; is_ergebnis) then cap(.n; "Berufserfahrung hat keinen Ergebnis-Punkt") else empty end)
           end),
          (if ($proj | length) < 1 or ($proj | length) > 3 then cap($proj[0].n // 1; "\($proj | length) Projektabschnitte, erwartet höchstens 3") else empty end),
          ($proj[] | . as $p
            | (if ($p.texts | length) == 0 then cap($p.n; "Rollenzeile fehlt") else empty end),
              (if ($p.bullets | length) < 3 or ($p.bullets | length) > 4 then cap($p.n; "\($p.bullets | length) Punkte, erwartet 3 bis 4 inklusive Ergebnis") else empty end),
              (if ([$p.bullets[] | select(is_ergebnis)] | length) != 1 then cap($p.n; "genau ein Punkt „- Ergebnis: …“ erwartet") else empty end),
              ($p.bullets[] | select(is_ergebnis | not) | select(.t | test("^- [^:]+: ") | not) | cap(.n; "Punkt ohne „<Aspekt>: “"))),
          (if ($tech | length) == 0 then cap(1; "Abschnitt „## Tech Stack“ fehlt")
           else $tech[0]
             | (if (.texts | length) != 1 or (.bullets | length) > 0 or ((.texts[0].t // "") | contains(" · ") | not)
                then cap(.n; "Tech Stack braucht genau eine Zeile mit Stichworten, getrennt durch „ · “") else empty end)
           end) ];

  def capT:
      [range(0; $secs | length) | select($secs[.].level == 1 and ($secs[.] | is_title | not))] as $bi
      | [ (if ($secs | length) == 0 or ($secs[0] | is_title | not) then cap($secs[0].n // 1; "Titel „# Merlin — Tätigkeiten (CV-Synthese)“ fehlt als erste Überschrift") else empty end),
          (if ($bi | length) > 15 then cap($secs[$bi[15]].n; "\($bi | length) Projektblöcke, höchstens 15") else empty end),
          ($bi[] | . as $i
            | ($secs[$i].n) as $n
            | ([range($i + 1; $secs | length) | select($secs[.].level == 1)][0] // ($secs | length)) as $end
            | ($secs[$i:$end]) as $members
            | ($members | map(.bullets) | add) as $bullets
            | (if ($members[1:] | any(.level == 2) | not) then cap($n; "Rollenzeile „## …“ fehlt") else empty end),
              (if ([$bullets[] | select(is_ergebnis | not)] | length) > 6 then cap($n; "mehr als 6 Punkte neben „- Ergebnis:“") else empty end),
              (if ([$bullets[] | select(is_ergebnis)] | length) > 1 then cap($n; "mehr als ein „- Ergebnis:“") else empty end)) ];

  ($item_violations + $fn_violations + (if $profile == "kandidaten" then capK else capT end))
  | sort_by(.line)
  | .[]
  | "\($file):\(.line): \(.rule): \(.detail)"
JQ
)"

out="$(jq -R -s -r --arg profile "$profile" --arg file "$file" \
  --rawfile ctx "$context_file" --slurpfile ev <(evidence_json) "$JQ_PROGRAM" "$file")"
if [[ -n "$out" ]]; then
  printf '%s\n' "$out"
  exit 1
fi
