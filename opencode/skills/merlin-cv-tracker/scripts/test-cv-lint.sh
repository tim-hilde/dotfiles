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
T_BLOCK="$(awk '/^#+ Format Merlin Tätigkeiten$/ {s=1; next} s && /^```/ {if (b) exit; b=1; next} b' "$SCRIPT_DIR/../SKILL.md")"
SAMPLE="$T_BLOCK"
BT=$'\x60'

lint() { RC=0; OUT="$("$LINT" "$@" 2>&1)" || RC=$?; }

expect_exit() { # name code args...
  local name="$1" code="$2"; shift 2
  lint "$@"
  if [[ $RC -eq $code ]]; then ok "$name"; else bad "$name (exit $RC)" "$OUT"; fi
}
expect_clean() { # name file
  lint "$2"
  if [[ $RC -eq 0 && -z "$OUT" ]]; then ok "$1"; else bad "$1 (exit $RC)" "$OUT"; fi
}
expect_only() { # name rule file: exit 1 and every output line names exactly this rule
  local name="$1" rule="$2" rules lines matching
  lint "$3"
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
rule_case() { variant "$1" "$3" "$4" && expect_only "$1" "$2" "$TMP/$1.md"; }
clean_case() { variant "$1" "$2" "$3" && expect_clean "$1" "$TMP/$1.md"; }

expect_exit "no arguments exits 2" 2
expect_exit "missing file exits 2" 2 "$TMP/missing.md"
expect_exit "unknown option exits 2" 2 --profile taetigkeiten "$FIXTURES/vault/_career-log/Kontext.md"

rule_case "backtick" identifier "Wissensverwaltung: Dokumente" "Wissensverwaltung: ${BT}Dokumente${BT}"
rule_case "snake_case" identifier "Wissensverwaltung: Dokumente" "Wissensverwaltung: request_transfer Dokumente"
rule_case "lowerCamelCase" identifier "Wissensverwaltung: Dokumente" "Wissensverwaltung: lookupContact Dokumente"
clean_case "GPT-5.1 and TypeScript" "Wissensverwaltung: Dokumente" "Wissensverwaltung: Dokumente GPT-5.1 TypeScript"
clean_case "names with digits stay clean" "Wissensverwaltung: Dokumente" "Wissensverwaltung: Dokumente v4 rerank-v3.5 H100"
rule_case "number with unit letters" number "Wissensverwaltung: Dokumente" "Wissensverwaltung: Dokumente 300ms 3x 50k"
rule_case "role line number" number "## Konzeption, Messung und Umsetzung" "## Verantwortung für 7 Entwickler"
rule_case "role line jargon" jargon "## Konzeption, Messung und Umsetzung" "## Konzeption mit ForwardTask und Umsetzung"

rule_case "Lage as a word" jargon "einer einzelnen Krisenlage oder" "einer einzelnen Lage oder"
rule_case "Outside-Judge" jargon "Wissensverwaltung: Dokumente" "Wissensverwaltung: Outside-Judge Dokumente"
clean_case "Krisenlagen stays clean" "allen Krisenlagen zuordnen" "allen Krisenlagen und Krisenlagen zuordnen"

pad() { printf 'x%.0s' $(seq "$1"); }
LONG_OLD="- Wissensverwaltung: Dokumente und Websites lassen sich einer einzelnen Krisenlage oder allen Krisenlagen zuordnen[^e3]"
rule_case "221 characters" length "$LONG_OLD" "- Wissensverwaltung: $(pad 202)[^e3]"
clean_case "220 characters" "$LONG_OLD" "- Wissensverwaltung: $(pad 201)[^e3]"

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
rule_case "bullet without footnote" footnote "zuordnen[^e3]" "zuordnen"

rule_case "unknown id" footnote "(ev-c3c3c3c3c3)" "(ev-ffffffffff)"
rule_case "changed quote word" footnote "shipped list 91.8 %“ —" "shipped lists 91.8 %“ —"
rule_case "marker without definition" footnote "zuordnen[^e3]" "zuordnen[^e9]"
variant kontext_ok "pflegbar[^e3]" "pflegbar[^e3][^k1]"
printf '%s\n' '[^k1]: „im Einsatz bei über 90 Kommunen“ — Kontext.md (kontext)' >> "$TMP/kontext_ok.md"
expect_clean "kontext quote in Kontext.md" "$TMP/kontext_ok.md"
variant kontext "pflegbar[^e3]" "pflegbar[^e3][^k1]"
printf '%s\n' '[^k1]: „im Einsatz bei über 90 Kommunen deutschlandweit“ — Kontext.md (kontext)' >> "$TMP/kontext.md"
expect_only "kontext quote not in Kontext.md" footnote "$TMP/kontext.md"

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
variant ctxdate "Wissensverwaltung: Dokumente" "Wissensverwaltung: Dokumente 3x schneller"
MERLIN_VAULT="$V3" expect_only "numbers in Kontext.md do not free a line that does not cite them" number "$TMP/ctxdate.md"

variant umlaut "- Ergebnis: Krisentelefon" "- Dialog: Rückmeldung von Müller zur Straße verbessert[^e4]"$'\n'"- Ergebnis: Krisentelefon"
printf '%s\n%s\n' "$(< "$TMP/umlaut.md")" '[^e4]: „Müller sagte “Hallo” zu Straße“ — merlin-spricht, Commit 3d3d3d3 (ev-d4d4d4d4d4)' > "$TMP/umlaut.md"
MERLIN_VAULT="$V2" expect_clean "umlaut quote with inner quotes" "$TMP/umlaut.md"

sed 's/verbessert\[^e4\]/verbessert[^e4][^e5]/' "$TMP/umlaut.md" > "$TMP/stale.md"
printf '%s\n' '[^e5]: „feat: old title“ — merlin-dashboard, PR #930 (ev-e5e5e5e5e5)' >> "$TMP/stale.md"
MERLIN_VAULT="$V2" expect_only "outdated pr_version is rejected" footnote "$TMP/stale.md"
sed -i.bak 's/feat: old title/feat: new title/; s/ev-e5e5e5e5e5/ev-f6f6f6f6f6/' "$TMP/stale.md"
MERLIN_VAULT="$V2" expect_clean "latest pr_version is accepted" "$TMP/stale.md"

variant unit "- Ergebnis: Krisentelefon" "- Latenz: von 800ms auf 300ms gesenkt, 3x schneller[^e6]"$'\n'"- Ergebnis: Krisentelefon"
printf '%s\n%s\n' "$(< "$TMP/unit.md")" '[^e6]: „latency 800ms → 300ms, 3x faster“ — merlin-spricht, Commit 5a5a5a5 (ev-a7a7a7a7a7)' > "$TMP/unit.md"
MERLIN_VAULT="$V2" expect_clean "number with unit is sourced by quote" "$TMP/unit.md"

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
expect_clean "taetigkeiten with 15 blocks" "$TMP/t15.md"
block_file "$TMP/t16.md" "$TITLE" 16
expect_only "taetigkeiten with 16 blocks" cap "$TMP/t16.md"
block_file "$TMP/tnotitle.md" "" 3
expect_only "taetigkeiten without title" cap "$TMP/tnotitle.md"
NFD="$TMP/$(printf 'Merlin Ta\xcc\x88tigkeiten.md')"
block_file "$NFD" "$TITLE" 16
expect_only "taetigkeiten with NFD file name" cap "$NFD"
block_file "$TMP/tnfdtitle.md" "$(printf '# Merlin — Ta\xcc\x88tigkeiten (CV-Synthese)')" 2
expect_clean "taetigkeiten title in NFD" "$TMP/tnfdtitle.md"
block_file "$TMP/t7.md" "$TITLE" 1
sed -i.bak 's/^- Betrieb: Plattform betrieben\[^e3\]$/- Betrieb: a[^e3]\n- Betrieb: b[^e3]\n- Betrieb: c[^e3]\n- Betrieb: d[^e3]\n- Betrieb: e[^e3]\n- Betrieb: f[^e3]\n- Betrieb: g[^e3]/' "$TMP/t7.md"
expect_only "taetigkeiten block with 7 bullets" cap "$TMP/t7.md"

if [[ -n "$T_BLOCK" ]]; then printf '%s\n' "$T_BLOCK" > "$TMP/skill-taetigkeiten.md"; fi
expect_clean "SKILL.md Tätigkeiten example passes the lint" "$TMP/skill-taetigkeiten.md"

echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
