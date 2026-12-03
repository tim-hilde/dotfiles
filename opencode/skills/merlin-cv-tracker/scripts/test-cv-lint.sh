#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINT="$SCRIPT_DIR/cv-lint.sh"
FIXTURES="$SCRIPT_DIR/fixtures"
PASS=0; FAIL=0
ok() { echo "ok - $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL - $1"; if [[ -n "${2:-}" ]]; then echo "$2" | sed 's/^/  /'; fi; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export MERLIN_VAULT="$FIXTURES/vault"
SAMPLE="$(cat "$FIXTURES/cv-kandidaten-sample.md")"
BT=$'\x60'

lint() { RC=0; OUT="$("$LINT" "$@" 2>&1)" || RC=$?; }

expect_exit() { # name code args...
  local name="$1" code="$2"; shift 2
  lint "$@"
  if [[ $RC -eq $code ]]; then ok "$name"; else bad "$name (exit $RC)" "$OUT"; fi
}
expect_clean() { # name profile file
  lint --profile "$2" "$3"
  if [[ $RC -eq 0 && -z "$OUT" ]]; then ok "$1"; else bad "$1 (exit $RC)" "$OUT"; fi
}
expect_only() { # name rule profile file: exit 1 and every output line names exactly this rule
  local name="$1" rule="$2" rules lines matching
  lint --profile "$3" "$4"
  rules="$(sed -nE 's/^.*:[0-9]+: ([a-z-]+): .*$/\1/p' <<< "$OUT" | sort -u | tr '\n' ' ')"
  lines="$(grep -c . <<< "$OUT" || true)"
  matching="$(grep -cE ':[0-9]+: [a-z-]+: ' <<< "$OUT" || true)"
  if [[ $RC -eq 1 && "$rules" == "$rule " && "$lines" -eq "$matching" ]]; then ok "$name"; else bad "$name (exit $RC, rules: $rules)" "$OUT"; fi
}
variant() { # name old new: writes $TMP/<name>.md from the sample
  local name="$1" old="$2" new="$3"
  if [[ "$SAMPLE" != *"$old"* ]]; then bad "variant $name: '$old' not in sample"; return 1; fi
  printf '%s\n' "${SAMPLE/"$old"/"$new"}" > "$TMP/$name.md"
}
rule_case() { variant "$1" "$3" "$4" && expect_only "$1" "$2" kandidaten "$TMP/$1.md"; }
clean_case() { variant "$1" "$2" "$3" && expect_clean "$1" kandidaten "$TMP/$1.md"; }

expect_exit "no arguments exits 2" 2
expect_exit "missing file exits 2" 2 --profile kandidaten "$TMP/missing.md"
expect_exit "unknown profile exits 2" 2 --profile nope "$FIXTURES/cv-kandidaten-sample.md"
expect_exit "missing profile exits 2" 2 "$FIXTURES/cv-kandidaten-sample.md"

expect_clean "sample passes" kandidaten "$FIXTURES/cv-kandidaten-sample.md"

rule_case "backtick" identifier "Krisentelefon: neues" "Krisentelefon: ${BT}neues${BT}"
rule_case "snake_case" identifier "Krisentelefon: neues" "Krisentelefon: request_transfer neues"
rule_case "lowerCamelCase" identifier "Krisentelefon: neues" "Krisentelefon: lookupContact neues"
clean_case "GPT-5.1 and TypeScript" "Krisentelefon: neues" "Krisentelefon: neues GPT-5.1 TypeScript"
clean_case "names with digits stay clean" "Krisentelefon: neues" "Krisentelefon: neues v4 rerank-v3.5 H100"
rule_case "number with unit letters" number "Krisentelefon: neues" "Krisentelefon: neues 300ms 3x 50k"
rule_case "role line number" number "Verantwortung für Architektur, Zuverlässigkeit und Betrieb" "Verantwortung für 7 Entwicklern"
rule_case "role line jargon" jargon "Verantwortung für Architektur, Zuverlässigkeit und Betrieb" "Verantwortung für ForwardTask und Betrieb"

rule_case "Lage as a word" jargon "für Krisenlagen konzipiert" "für die Lage konzipiert"
rule_case "Outside-Judge" jargon "Krisentelefon: neues" "Krisentelefon: Outside-Judge neues"
clean_case "Krisenlagen stays clean" "für Krisenlagen konzipiert" "für Krisenlagen und Krisenlagen konzipiert"

pad() { printf 'x%.0s' $(seq "$1"); }
LONG_OLD="- Krisentelefon: neues Produktprofil für Krisenlagen konzipiert und umgesetzt, vom Datenmodell über Dashboard und Wissensverwaltung bis zur Auswertung[^e3]"
rule_case "221 characters" length "$LONG_OLD" "- Krisentelefon: $(pad 206)[^e3]"
clean_case "220 characters" "$LONG_OLD" "- Krisentelefon: $(pad 205)[^e3]"

rule_case "unsourced 93 %" number "91,8 %" "93 %"
rule_case "9 does not match 1238" number "1.238 Straßen" "9 Straßen"
rule_case "76 does not match 75.4" number "75,4 %" "76 %"
clean_case "75 matches 75.4" "75,4 %" "75 %"
clean_case "thousands reading matches 1238" "1.238 Straßen" "1238 Straßen"
rule_case "code volume" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 7.186 Zeilen)"
rule_case "code volume singular Datei" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 1 Datei)"
rule_case "code volume singular Zeile" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 1 Zeile)"
rule_case "code volume singular Commit" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 1 Commit)"
rule_case "code volume singular line" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 1 line)"
rule_case "code volume singular file" code-volume "(Benchmark über 1.238 Straßen)" "(Benchmark über 1.238 Straßen und 1 file)"
rule_case "bullet without footnote" footnote "Auswertung[^e3]" "Auswertung"

rule_case "unknown id" footnote "(ev-c3c3c3c3c3)" "(ev-ffffffffff)"
rule_case "changed quote word" footnote "shipped list 91.8 %“ —" "shipped lists 91.8 %“ —"
rule_case "marker without definition" footnote "Auswertung[^e3]" "Auswertung[^e9]"
rule_case "kontext quote not in Kontext.md" footnote "„im Einsatz bei über 90 Kommunen“ —" "„im Einsatz bei über 90 Kommunen deutschlandweit“ —"

# the committed fixture evidence stays as specified; extra records live in a temp copy
V2="$TMP/vault2"; mkdir -p "$V2/_career-log/evidence"
cp "$FIXTURES/vault/_career-log/Kontext.md" "$V2/_career-log/"
cp "$FIXTURES/vault/_career-log/evidence/2026-11.ndjson" "$V2/_career-log/evidence/"
cat >> "$V2/_career-log/evidence/2026-11.ndjson" <<'EOF'
{"id":"ev-d4d4d4d4d4","repo":"merlin-spricht","kind":"commit","ref":"3d3d3d3","date":"2026-11-20","commits":["3d3d3d3"],"quote":"Müller sagte “Hallo” zu Straße","quote_sha":"0"}
{"id":"ev-a7a7a7a7a7","repo":"merlin-spricht","kind":"commit","ref":"5a5a5a5","date":"2026-11-22","commits":["5a5a5a5"],"quote":"latency 800ms → 300ms, 3x faster","quote_sha":"0"}
{"id":"ev-e5e5e5e5e5","repo":"merlin-dashboard","kind":"pr-title","ref":"PR#930","date":"2026-11-21T09:00:00Z","commits":["4e4e4e4"],"quote":"feat: old title","quote_sha":"0","pr_version":"v1","collected_at":"2026-11-21T10:00:00Z"}
{"id":"ev-f6f6f6f6f6","repo":"merlin-dashboard","kind":"pr-title","ref":"PR#930","date":"2026-11-21T09:00:00Z","commits":["4e4e4e4"],"quote":"feat: new title","quote_sha":"0","pr_version":"v2","collected_at":"2026-12-01T10:00:00Z"}
EOF
V3="$TMP/vault3"; mkdir -p "$V3/_career-log/evidence"
cp "$FIXTURES/vault/_career-log/evidence/2026-11.ndjson" "$V3/_career-log/evidence/"
{ cat "$FIXTURES/vault/_career-log/Kontext.md"; echo "Stand 2026-12-03"; } > "$V3/_career-log/Kontext.md"
variant ctxdate "Krisentelefon: neues" "Krisentelefon: neues 3x schneller"
MERLIN_VAULT="$V3" expect_only "numbers in Kontext.md do not free a line that does not cite them" number kandidaten "$TMP/ctxdate.md"

variant umlaut "- Ergebnis: Telefonassistent" "- Dialog: Rückmeldung von Müller zur Straße verbessert[^e4]"$'\n'"- Ergebnis: Telefonassistent"
printf '%s\n%s\n' "$(< "$TMP/umlaut.md")" '[^e4]: „Müller sagte “Hallo” zu Straße“ — merlin-spricht, Commit 3d3d3d3 (ev-d4d4d4d4d4)' > "$TMP/umlaut.md"
MERLIN_VAULT="$V2" expect_clean "umlaut quote with inner quotes" kandidaten "$TMP/umlaut.md"

sed 's/verbessert\[^e4\]/verbessert[^e4][^e5]/' "$TMP/umlaut.md" > "$TMP/stale.md"
printf '%s\n' '[^e5]: „feat: old title“ — merlin-dashboard, PR #930 (ev-e5e5e5e5e5)' >> "$TMP/stale.md"
MERLIN_VAULT="$V2" expect_only "outdated pr_version is rejected" footnote kandidaten "$TMP/stale.md"
sed -i.bak 's/feat: old title/feat: new title/; s/ev-e5e5e5e5e5/ev-f6f6f6f6f6/' "$TMP/stale.md"
MERLIN_VAULT="$V2" expect_clean "latest pr_version is accepted" kandidaten "$TMP/stale.md"

variant unit "- Ergebnis: Telefonassistent" "- Latenz: von 800ms auf 300ms gesenkt, 3x schneller[^e6]"$'\n'"- Ergebnis: Telefonassistent"
printf '%s\n%s\n' "$(< "$TMP/unit.md")" '[^e6]: „latency 800ms → 300ms, 3x faster“ — merlin-spricht, Commit 5a5a5a5 (ev-a7a7a7a7a7)' > "$TMP/unit.md"
MERLIN_VAULT="$V2" expect_clean "number with unit is sourced by quote" kandidaten "$TMP/unit.md"

BE_BULLET="- Weiterentwicklung und Betrieb einer KI-Plattform für Kommunalverwaltungen, im Einsatz bei über 90 Kommunen[^k1]"
rule_case "Berufserfahrung with 5 bullets" cap "## Berufserfahrung: Merlin"$'\n'"$BE_BULLET" "## Berufserfahrung: Merlin"$'\n'"$BE_BULLET"$'\n'"$BE_BULLET"$'\n'"$BE_BULLET"$'\n'"$BE_BULLET"$'\n'"$BE_BULLET"
variant be_ergebnis "## Berufserfahrung: Merlin"$'\n'"$BE_BULLET" "## Berufserfahrung: Merlin"$'\n'"$BE_BULLET"$'\n'"- Ergebnis: im Einsatz bei über 90 Kommunen[^k1]"
expect_only "Berufserfahrung with Ergebnis" cap kandidaten "$TMP/be_ergebnis.md"
if grep -q "Berufserfahrung darf keinen Ergebnis-Punkt haben" <<< "$OUT"; then ok "Berufserfahrung message"; else bad "Berufserfahrung message" "$OUT"; fi
rule_case "kandidaten without title" cap "# CV-Kandidaten (Stand 2026-12-03)" "# Etwas anderes"
rule_case "project without role line" cap "Verantwortung für Architektur, Zuverlässigkeit und Betrieb"$'\n' ""
rule_case "project without Ergebnis" cap "- Ergebnis: Telefonassistent im Einsatz bei über 90 Kommunen[^k1]" "- Zuverlässigkeit: Telefonassistent im Einsatz bei über 90 Kommunen[^k1]"
ASPECT_OLD="- Krisentelefon: neues Produktprofil"
ERG_OLD="- Ergebnis: Telefonassistent im Einsatz bei über 90 Kommunen[^k1]"
clean_case "4 aspects plus Ergebnis" "$ASPECT_OLD" "- Aspekt: a[^e3]"$'\n'"- Aspekt: b[^e3]"$'\n'"$ASPECT_OLD"
rule_case "5 aspects plus Ergebnis" cap "$ASPECT_OLD" "- Aspekt: a[^e3]"$'\n'"- Aspekt: b[^e3]"$'\n'"- Aspekt: c[^e3]"$'\n'"$ASPECT_OLD"
clean_case "2 project sections" "## Tech Stack" "## Projekt B"$'\n'"Rolle"$'\n'"- Aspekt: a[^e3]"$'\n'"- Ergebnis: b[^e3]"$'\n'"## Tech Stack"
rule_case "4 project sections" cap "## Tech Stack" "## Projekt B"$'\n'"Rolle"$'\n'"- Aspekt: a[^e3]"$'\n'"- Ergebnis: b[^e3]"$'\n\n'"## Projekt C"$'\n'"Rolle"$'\n'"- Aspekt: a[^e3]"$'\n'"- Ergebnis: b[^e3]"$'\n\n'"## Projekt D"$'\n'"Rolle"$'\n'"- Aspekt: a[^e3]"$'\n'"- Ergebnis: b[^e3]"$'\n\n'"## Tech Stack"
rule_case "Tech Stack missing" cap "## Tech Stack" "## Weiteres"

TITLE="# Merlin — Tätigkeiten (CV-Synthese)"
block_file() { # file title count
  { printf -- '---\ntags: [cv]\n---\n'
    if [[ -n "$2" ]]; then printf '%s\n\n' "$2"; fi
    local i=0 name
    for name in A B C D E F G H I J K L M N O P; do
      i=$((i+1)); if [[ $i -gt $3 ]]; then break; fi
      printf '# Projekt %s\n## Entwicklerin\n- Betrieb: Plattform betrieben[^e3]\n- Ergebnis: stabil[^e3]\n\n' "$name"
    done
    printf '[^e3]: „feat(krise): documents and websites for only this Lage or for all Lagen“ — merlin-dashboard, PR #926 (ev-c3c3c3c3c3)\n'; } > "$1"
}
block_file "$TMP/t15.md" "$TITLE" 15
expect_clean "taetigkeiten with 15 blocks" taetigkeiten "$TMP/t15.md"
block_file "$TMP/t16.md" "$TITLE" 16
expect_only "taetigkeiten with 16 blocks" cap taetigkeiten "$TMP/t16.md"
block_file "$TMP/tnotitle.md" "" 3
expect_only "taetigkeiten without title" cap taetigkeiten "$TMP/tnotitle.md"
NFD="$TMP/$(printf 'Merlin Ta\xcc\x88tigkeiten.md')"
block_file "$NFD" "$TITLE" 16
expect_only "taetigkeiten with NFD file name" cap taetigkeiten "$NFD"
block_file "$TMP/tnfdtitle.md" "$(printf '# Merlin — Ta\xcc\x88tigkeiten (CV-Synthese)')" 2
expect_clean "taetigkeiten title in NFD" taetigkeiten "$TMP/tnfdtitle.md"
block_file "$TMP/t7.md" "$TITLE" 1
sed -i.bak 's/^- Betrieb: Plattform betrieben\[^e3\]$/- Betrieb: a[^e3]\n- Betrieb: b[^e3]\n- Betrieb: c[^e3]\n- Betrieb: d[^e3]\n- Betrieb: e[^e3]\n- Betrieb: f[^e3]\n- Betrieb: g[^e3]/' "$TMP/t7.md"
expect_only "taetigkeiten block with 7 bullets" cap taetigkeiten "$TMP/t7.md"

SKILL_BLOCK="$(awk '/^#+ Format CV-Kandidaten$/ {s=1; next} s && /^```/ {if (b) exit; b=1; next} b' "$SCRIPT_DIR/../SKILL.md")"
if [[ -n "$SKILL_BLOCK" && "$SKILL_BLOCK" == "$SAMPLE" ]]; then ok "SKILL.md format example matches the fixture"
else bad "SKILL.md format example matches the fixture" "$(diff <(printf '%s\n' "$SKILL_BLOCK") "$FIXTURES/cv-kandidaten-sample.md" || true)"; fi

T_BLOCK="$(awk '/^#+ Format Merlin Tätigkeiten$/ {s=1; next} s && /^```/ {if (b) exit; b=1; next} b' "$SCRIPT_DIR/../SKILL.md")"
if [[ -n "$T_BLOCK" ]]; then printf '%s\n' "$T_BLOCK" > "$TMP/skill-taetigkeiten.md"; fi
expect_clean "SKILL.md Tätigkeiten example passes the lint" taetigkeiten "$TMP/skill-taetigkeiten.md"

echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
