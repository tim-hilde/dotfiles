#!/usr/bin/env bash
set -euo pipefail

# launchd starts with a minimal environment — set everything explicitly so git,
# opencode, jq and obsidian resolve on both Intel and Apple-Silicon Homebrew paths.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export HOME="/Users/tim"

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="$HOME/Library/Logs"
mkdir -p "$LOG_DIR"
OUT_LOG="$LOG_DIR/merlin-cv-tracker.out.log"
ERR_LOG="$LOG_DIR/merlin-cv-tracker.err.log"

ts() { date '+%Y-%m-%dT%H:%M:%S'; }
echo "[$(ts)] run-capture start (skill: $SKILL_DIR)" >> "$OUT_LOG"

# build is the primary agent with permission '*: allow', so no headless prompt stalls.
AGENT="${MERLIN_CV_AGENT:-build}"
# Pin the model so the daily cron run is reproducible regardless of opencode's
# interactive default; overridable via MERLIN_CV_MODEL.
MODEL="${MERLIN_CV_MODEL:-opencode/deepseek-v4-flash-free}"

PROMPT="Aktiviere den Skill 'merlin-cv-tracker' im capture-Modus und folge dem Ablauf EXAKT \
(alle Schritte im SKILL.md). Repo-Basis: /Users/tim/code/Merlin. Vault: /Users/tim/Zettelkasten. \
1) commit-collector.sh nach /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson schreiben; N = Zeilenzahl. Leer -> Ende. \
2) NDJSON nach Kalendertag gruppieren und Tage AELTESTER ZUERST abarbeiten. \
3) Jeden Commit klassifizieren - KEINE Auslassung: jeder Commit MUSS als Rohdaten-Zeile in \
genau einer Einheit erscheinen. 4) An die Monatsnotiz(en) unter _career-log anhaengen, \
Tagesueberschriften chronologisch aufsteigend, Commit in die Notiz SEINES Monats. \
5) PFLICHT: die geschriebenen Rohdaten-Commit-Zeilen zaehlen; muss exakt N sein, sonst \
fehlende ergaenzen. 6) ERST DANN /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson in commit-confirm.sh pipen. \
Confirm nie vor dem Notiz-Write, und nur Commits, die wirklich in der Notiz stehen. \
Kein git fetch und kein evidence-collect.sh — das erledigt der Wrapper."

# Fetch first so the collectors see the integration branches as they are on the remote.
# A failing fetch is logged and skipped; it never aborts the run.
MERLIN_REPO_BASE="${MERLIN_REPO_BASE:-/Users/tim/code/Merlin}"
for repo in "$MERLIN_REPO_BASE"/*/; do
  [[ -e "${repo}.git" ]] || continue
  if ! git -C "$repo" fetch --quiet >> "$OUT_LOG" 2>> "$ERR_LOG"; then
    echo "[$(ts)] run-capture: git fetch FAILED in $repo" >> "$ERR_LOG"
  fi
done

ai_code=0
opencode run --agent "$AGENT" --model "$MODEL" "$PROMPT" >> "$OUT_LOG" 2>> "$ERR_LOG" || ai_code=$?
if [[ "$ai_code" -eq 0 ]]; then
  echo "[$(ts)] run-capture ok" >> "$OUT_LOG"
else
  echo "[$(ts)] run-capture FAILED (exit $ai_code)" >> "$ERR_LOG"
fi

# Evidence runs after the AI step, whatever its outcome.
evidence_code=0
bash "$SKILL_DIR/scripts/evidence-collect.sh" --since "$(date -v-60d +%Y-%m-%d)" >> "$OUT_LOG" 2>> "$ERR_LOG" || evidence_code=$?
if [[ "$evidence_code" -ne 0 ]]; then
  echo "[$(ts)] evidence-collect FAILED (exit $evidence_code)" >> "$ERR_LOG"
fi

if [[ "$ai_code" -ne 0 ]]; then
  exit "$ai_code"
fi
exit "$evidence_code"
