---
name: merlin-cv-tracker
description: >
  Erfasst und klassifiziert Tims Git-Commits in den Merlin-Repos für seinen
  Lebenslauf in Obsidian. Use when capturing daily commit activity for CV
  tracking (capture-Modus, via Cron) oder beim Zusammenfassen erfasster
  Tätigkeiten zu CV-Bullets (synthesize-Modus).
---

# Merlin CV-Tracker

Zwei Modi. Der Aufruf-Prompt nennt den Modus explizit (`capture` oder `synthesize`).

## Gemeinsame Konstanten

- Repo-Basis: `/Users/tim/code/Merlin` (alle Unterordner mit `.git`).
- Vault: `/Users/tim/Zettelkasten`.
- Tier-1-Log: `_career-log/YYYY-MM Commit-Log.md`.
- State: `_career-log/.merlin-cv-tracker-state.json` (vom Collector verwaltet — NIE manuell editieren).
- Tier-2-Notiz: `_career-log/Merlin Tätigkeiten.md` (im erlaubten Unterordner, nicht im Vault-Root).
- Collector: `scripts/commit-collector.sh` (relativ zu diesem Skill).
- Belegskript: `scripts/evidence-collect.sh --since YYYY-MM-DD [--until YYYY-MM-DD]` (relativ zu diesem Skill) — schreibt wörtliche Zitate aus Commit-Texten, Projekt-Docs und gemergten PRs nach `_career-log/evidence/YYYY-MM.ndjson`. Deterministisch, ohne KI.
- Belege: `_career-log/evidence/YYYY-MM.ndjson` (Monatsdateien; bestehende Zeilen werden nie geändert).
- Synthese-Dateien und -Ordner unter `_career-log/`: `CV-Kandidaten.md`, `Kontext.md`, `evidence/`, `drafts/` (Entwürfe, Digests) und `archive/` (frühere Fassungen).
- Integrationsbranch: Der Collector liest je Repo alle vorhandenen Integrationsbranches (`origin/staging`, `origin/dev`, `origin/main`; git zählt Commits mehrfach erreichbarer Branches nur einmal), mit einem Fenster von 60 Tagen vor dem letzten verarbeiteten Commit (erster Lauf: 30 Tage); ohne origin-Branch: HEAD.

## Capture-Modus (Tier 1)

Ziel: neue Commits klassifizieren und an die Monatsnotiz anhängen. **Determinismus
liegt in den Skripten** — du klassifizierst nur.

**Kritische Reihenfolge (kein Datenverlust):** `collect` ist read-only und schreibt
KEINEN State. Erst NACHDEM die Notiz persistiert ist, rufst du `confirm` auf, um die
verarbeiteten Commits als erledigt zu markieren. Brichst du vor dem Notiz-Write ab,
bleibt der State unverändert und dieselben Commits werden beim nächsten Lauf erneut
angeboten.

### Ablauf

0. **Nur bei Start im Chat:** `run-capture.sh` erledigt Schritt 0 selbst und lässt ihn im Prompt weg ("Kein git fetch und kein evidence-collect.sh — das erledigt der Wrapper"). Startet Tim Capture im Chat, führst du vor Schritt 1 diese beiden Befehle aus:
   - Fetch-Schleife: `for r in /Users/tim/code/Merlin/*/; do [ -e "${r}.git" ] && git -C "$r" fetch --quiet; done` — ein Fehler bricht nicht ab.
   - Belege: `bash <skill-dir>/scripts/evidence-collect.sh --since $(date -v-60d +%Y-%m-%d)`.

1. **Collect** (read-only):
   `bash <skill-dir>/scripts/commit-collector.sh > /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson`
   Gibt NDJSON aus, **global chronologisch sortiert (ältester zuerst)**, eine kompakte
   Zeile pro Commit (`repo, hash, date, subject, stat`). Schreibe die Ausgabe in die
   Datei oben, damit du sie verlässlich weiterverarbeiten kannst. Leere Ausgabe → nichts
   Neues → sauberer Exit, KEIN Notiz-Write, KEIN confirm.
   - Zähle die Commits: `wc -l < /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson`. Merke dir diese Zahl N.

2. **Tag-weise verarbeiten (gegen Auslassung).** Gruppiere die NDJSON nach `date[0:10]`
   (Kalendertag). Arbeite die Tage in chronologischer Reihenfolge ab — **ältester Tag
   zuerst**. Innerhalb eines Tages nach logischen Einheiten bündeln (zusammengehörige
   Commits eines Themas, NICHT 1:1). So bleibt jede Teilmenge klein genug, dass kein
   Commit verloren geht.
   - Praktisch: `jq -r '.date[0:10]' /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson | sort -u` liefert die
     Tagesliste; pro Tag mit `jq -c 'select(.date[0:10]=="<TAG>")'` filtern.

3. Pro Einheit einen Eintrag im Schema-Vertrag (unten) erzeugen. **JEDER Commit aus der
   collect-Ausgabe MUSS in genau einer Einheit als Rohdaten-Zeile auftauchen** — keine
   Auslassung, keine Dopplung.

4. An `_career-log/YYYY-MM Commit-Log.md` anhängen. **Die `##`-Tagesüberschriften müssen
   chronologisch aufsteigend sein.** Commits eines Tages stehen unter diesem Tag.
   Monatszuordnung: ein Commit gehört in die Notiz seines eigenen Monats (`date[0:7]`),
   nicht in den Monat der "Einheit". Existiert die Monatsnotiz nicht, mit Frontmatter-
   Header anlegen.

5. **Vollständigkeit verifizieren (PFLICHT vor confirm):** Zähle die Rohdaten-Zeilen, die
   du in die Notiz(en) geschrieben hast (Zeilen, die mit `> - \`` beginnen). Diese Zahl
   MUSS exakt N (aus Schritt 1) sein. Stimmt sie nicht: ergänze die fehlenden Commits,
   bis sie stimmt. Erst dann weiter.

6. **Confirm** (erst jetzt, State-Write): NUR die Commits confirmen, die tatsächlich in
   der Notiz stehen. Im Normalfall (Vollständigkeit ok) ist das die komplette collect-
   Ausgabe:
   `cat /Users/tim/Zettelkasten/_career-log/.merlin-collect.ndjson | bash <skill-dir>/scripts/commit-confirm.sh`
   Falls du (ausnahmsweise) nicht alle schreiben konntest: confirme nur die geschriebenen,
   indem du die NDJSON auf deren Hashes filterst. Idempotent, atomar. Nicht-confirmte
   Commits werden beim nächsten Lauf erneut angeboten — kein Verlust.

### Schema-Vertrag (Pflichtfelder pro Einheit)

Gilt für neue Einheiten. Alte Einträge bleiben, wie sie sind — nicht umschreiben. Pflichtfelder neuer Einheiten: **Kompetenz**, **Stack**, **Zusammenfassung**, **Rohdaten**. **Impact** und **Offene Deutung** entfallen.

```markdown
## <ISO-Datum des jüngsten Commits der Einheit>
### <Thema> (<repo>)
- **Kompetenz**: <z.B. Observability, Security, Testing, Frontend-Architektur>
- **Stack**: <z.B. Python, TypeScript, Langfuse, Docker>
- **Zusammenfassung**: <1 Satz, was fachlich passiert ist>
> Rohdaten (nicht editieren) — <n> Commits<, PR #… falls aus Subject erkennbar>:
> - `<repo>` `<short-hash>` <ISO-Datum> — <subject> [<branch|PR falls bekannt>] (<stat-kurzform>)
> - …
```

Regeln:
- **Rohdaten wörtlich.** Subject unverändert übernehmen. Short-Hash = erste 7 Zeichen
  des `hash`-Felds. `stat`-Feld als Kurzform übernehmen.
- PR-/Branch-Kontext nur eintragen, wenn aus einem Merge-Subject oder Branch-Präfix
  ableitbar; sonst weglassen — nicht erfinden.
- Keine Zahl erfinden: Zahlen stehen nur in den Rohdaten oder den Belegen, nie in Kompetenz, Stack oder Zusammenfassung.
- Keine Kommentare/Narration außerhalb des Schemas.

### Monatsnotiz-Header (beim ersten Anlegen)

```markdown
---
Links: "[[Berufliche Zukunftsplanung]]"
type: career-log
---
# <Monat Jahr> — Commit-Log
```

### Schreiben (CLI + Fallback)

- Bevorzugt: `obsidian append path="_career-log/<YYYY-MM> Commit-Log.md" content="…"`.
- Fallback (Obsidian nicht erreichbar / headless): atomarer Datei-Append an
  `/Users/tim/Zettelkasten/_career-log/<YYYY-MM> Commit-Log.md` (Datei ggf. mit Header anlegen).

## Synthesize-Modus (Tier 2)

Ziel: aus Monatsnotizen, Belegen und Kontextkarte zwei Ergebnisdateien bauen, die im
Erstscreening eines Recruiters überzeugen: kurze Punkte mit belegter Wirkung, nach
Projekten geordnet, ohne Code-Namen. Zielbild ist ein Senior AI/LLM Engineer, der
KI-Systeme von der Skizze bis zum Betrieb verantwortet. Sprache: Deutsch.

- `/Users/tim/Zettelkasten/_career-log/Merlin Tätigkeiten.md`: alle Projekte, wird bei jeder Synthese komplett neu geschrieben.
- `/Users/tim/Zettelkasten/_career-log/CV-Kandidaten.md`: Auswahl im Format von Tims Lebenslauf, zum Übertragen von Hand.

`Lebenslauf.md` und `Berufliche Projekte.md` werden nicht verändert.

### Pfade

- **Immer ABSOLUTE Pfade verwenden** (`/Users/tim/Zettelkasten/_career-log/…`), nie
  vault-relative Globs. Grund: ein relativer Glob `_career-log/*.md` löst gegen das
  Vault-Root `/Users/tim/Zettelkasten/*` auf und wird headless abgelehnt; der absolute
  Pfad fällt unter die `_career-log/**`-Allow-Regel.
- **Nichts außerhalb von `_career-log/` lesen oder schreiben.** Auch nicht `Lebenslauf.md`
  oder `Berufliche Projekte.md`: Sie liegen außerhalb der erlaubten Pfade. Rolle,
  Reichweite und Zielrichtung stehen in `Kontext.md`; das Format steht unten vollständig.
- Arbeitsordner: `/Users/tim/Zettelkasten/_career-log/drafts/` (Entwürfe, Digests) und
  `/Users/tim/Zettelkasten/_career-log/archive/` (frühere Fassungen). Fehlen sie, mit `mkdir -p` anlegen. Zu Beginn jedes Laufs alte `drafts/digest-*.md` löschen.

### Eingaben

Zeitraum: alle Monatsnotizen, oder der Zeitraum, den der Prompt nennt. `Merlin Tätigkeiten.md`
deckt immer alle erfassten Monate ab: Ein genannter Zeitraum begrenzt nur, für welche Monate
neue Digests entstehen. Frühere Projekte fallen nie weg.

1. **Monatsnotizen** `/Users/tim/Zettelkasten/_career-log/YYYY-MM Commit-Log.md`. Pro Einheit
   Kompetenz, Stack, Zusammenfassung und Rohdaten. Die Zusammenfassung sagt, was fachlich
   passiert ist; die Rohdaten-Subjects zeigen Scopes und PR-Nummern. Ältere Einheiten
   haben noch **Impact** und **Offene Deutung**: Das sind höchstens Hinweise, worum es in
   der Einheit ging, nie eine Quelle für eine Zahl oder eine Fußnote.
2. **Belege pro Monat:** `bash <skill-dir>/scripts/evidence-join.sh --month YYYY-MM`
   gibt pro Einheit eine NDJSON-Zeile `{month, day, repo, title, hashes, evidence}` aus
   (`evidence` = Beleg-IDs, über Commit-Hashes verknüpft), am Ende eine Zeile
   `{month, unlinked}` mit den Belegen des Monats ohne Einheit. Unverknüpfte Belege
   gehören trotzdem zu Tims Arbeit (etwa ein PR, dessen Commits in einem anderen Monat
   erfasst sind); ordne sie über Repo und Thema einem Vorhaben zu oder lass sie liegen.
   Die Zitate zu den IDs holst du so:
   `jq -c --argjson ids '["ev-…","ev-…"]' 'select(.id as $i | $ids | index($i))' /Users/tim/Zettelkasten/_career-log/evidence/*.ndjson`
   Ein Beleg ist `{id, repo, kind, ref, date, commits, quote, …}`; `kind` ist `commit`
   (Commit-Text), `pr` (Satz aus der PR-Beschreibung), `pr-title` (PR-Titel) oder `doc`
   (Projektdokument). `evidence-join.sh` liefert bei PRs nur die neueste Fassung;
   zitiere nur IDs aus seiner Ausgabe, eine veraltete Fassung lehnt `cv-lint.sh` ab.
3. **Kontextkarte** `/Users/tim/Zettelkasten/_career-log/Kontext.md`: Rolle(n) mit
   Zeitraum, Produkte, Reichweite, Verantwortungsumfang, Zielrichtung. Einzige Quelle für
   Geschäftszahlen (Kommunen, Nutzer, Anrufe) und für Rollenwörter. Fehlt die Datei, läuft
   die Synthese ohne Geschäftszahlen und Rollenwörter weiter; sag das im Abschlussbericht.

### Gruppierung: Produkt → Vorhaben

- Erst nach **Produkt**: Merlin-Spricht, Merlin-Schreibt, Dashboard, RIS-MVP,
  Plattform/Infrastruktur (repo-übergreifend: CI, Deployment, Observability, Cluster).
  Das Repo gibt das Produkt meist vor.
- Darin nach **Vorhaben**, über Tage und Monate hinweg, nicht nach Tag. PR-Titel und
  Commit-Scopes (`feat(krise): …`) helfen beim Bündeln. Ein Feature wie das
  Krisentelefon ist ein Block, auch wenn es sich über Repos und Monate zieht.
- Ein Projektblock in `Merlin Tätigkeiten.md` ist ein Vorhaben. Mehr als 15 Vorhaben:
  kleine Vorhaben eines Produkts zu einem Block zusammenlegen.

### Großer Zeitraum (über 2 Monate)

Ein Kontext reicht dann nicht für alle Einheiten und Belege. Starte **einen Subagent pro
Monat**, parallel. Jeder bekommt: den Monat, die absoluten Pfade, den
`evidence-join.sh`-Befehl, den `jq`-Befehl für die Zitate aus „Eingaben“, die Abschnitte
„Gruppierung“ und „Inhaltsregeln“ und das Digest-Format unten. `<skill-dir>` löst du vorher
zum absoluten Pfad dieses Skills auf; der Subagent kennt ihn nicht. Er schreibt
`/Users/tim/Zettelkasten/_career-log/drafts/digest-YYYY-MM.md` und sonst nichts. Steht
kein Subagent-Werkzeug zur Verfügung, schreibst du die Digests nacheinander selbst.

Digest-Format (Zitate wörtlich, mit Rahmen; keine fertigen CV-Punkte):

```markdown
# Digest 2026-11

## Merlin-Spricht › Erkennung von Straßennamen
- Was: Straßenliste für die Spracherkennung gekürzt und gegen eine Hold-out-Stimme gemessen
- Stack: Python, LiveKit
- ev-a1a1a1a1a1 (merlin-spricht, Commit 1a7e9eb, 2026-11-18): „Measured on 1238 streets: no list 75.4 %, shipped list 91.8 %“ — Benchmark Freiburg
- ev-b2b2b2b2b2 (merlin-spricht, Commit 2c1a3a5, 2026-11-19): „Rosbach on the hold-out voice: whole catalog (A) 97.9 %“ — Hold-out-Messung Rosbach
```

Danach liest du alle Digests dieses Laufs (nur diese), führst gleiche Vorhaben über die Monate zusammen und
schreibst daraus die beiden Entwürfe. Bis 2 Monate arbeitest du direkt aus den Eingaben.

### Inhaltsregeln

- **Recruiter-Sprache:** `<Aspekt>: <Verb + Tätigkeit + Wirkung>`, fachlich statt technisch.
  Schreib, was das System für Bürger und Verwaltung leistet, nicht wie die Funktion
  heißt. Keine Code-Bezeichner, keine Backticks, kein internes Vokabular (Lage,
  Recourse, ForwardTask und die übrige Jargonliste in `cv-lint.sh`). Interne Begriffe
  übersetzen: „Krisenlage“ statt „Lage“.
- **Punkte ohne Zahl sind erlaubt**, wenn sie Verantwortung, Architektur oder ein
  ausgeliefertes Ergebnis zeigen. Ihre Fußnote zeigt dann auf einen `pr-title`- oder
  Commit-Beleg. Architekturarbeit nicht weglassen, nur weil sie keine Zahl hat.
- **Jede Zahl steht wörtlich in einem Fußnotenzitat des Punkts (Beleg oder `kontext`).** Eine Zahl aus `Kontext.md` zählt nur, wenn der Punkt sie über eine `kontext`-Fußnote zitiert.
  Dezimalkomma statt -punkt und Tausenderpunkt sind erlaubt, ebenso Runden auf eine ganze
  Zahl; sonst nichts ändern, nichts ausrechnen.
- **Eine Zahl behält ihren Rahmen** aus dem Zitat: „im Benchmark über 1.238 Straßen“, „im
  Testset“, „in der Produktion vom … bis …“, Ort oder Kunde. Ein Benchmark-Wert erscheint
  nie als Produktionswert.
- **Keine Code-Umfangszahlen** (Zeile/Zeilen, Datei/Dateien, Commit/Commits, line, file) als Wirkung.
- **Rollenwörter** wie „eigenverantwortlich“, „geleitet“, „geführt“ oder „Lead“ nur, wenn
  `Kontext.md` sie deckt. Sonst beschreibt die Rolle, was Tim getan hat
  („Konzeption und Umsetzung“).
- **Rauschen in Belegen wird nicht zitiert.** Das Belegskript bewertet nicht; es sammelt
  jede Zeile mit Zahlenmuster. Kein Zitat für Testzählungen („42 passed“),
  Versionsnummern, Konfigurations- und Timeout-Werte, Zwischenstände einer Messreihe, die
  ein späterer Beleg überholt, oder Zahlen über fremde Systeme. Ein Beleg taugt, wenn er
  ein Ergebnis, einen Umfang oder eine Wirkung von Tims Arbeit beschreibt.
- Ein Punkt hat höchstens 220 Zeichen ohne Fußnotenmarker. Jeder Punkt, auch
  `- Ergebnis:`, trägt mindestens eine Fußnote.

**Fußnoten:** `[^<label>]: „<Zitat>“ — <Freitext> (<id>)`.
- `<Zitat>` ist ein wörtlicher, zusammenhängender Ausschnitt aus `quote` des Belegs, in
  der Originalsprache, ohne jede Änderung. Bei `Kontext.md` steht es wörtlich dort.
- `<Freitext>` nennt die Quelle: Repo, `Commit <kurzhash>`, `PR #<n>` oder Dokumentpfad, Datum.
- `<id>` ist die Beleg-ID (`ev-` + 10 Hex-Zeichen) oder `kontext`.
- Labels sind je Datei eindeutig: `e1`, `e2`, … für Belege, `k1`, … für `Kontext.md`.
  Die Fußnoten stehen gesammelt am Dateiende, jede Datei hat ihre eigenen.

### Format Merlin Tätigkeiten

Frontmatter, Titel `# Merlin — Tätigkeiten (CV-Synthese)`, dann höchstens 15 Blöcke
`# <Projekt>` mit Rollenzeile `## <Rolle>`, je höchstens 6 Punkte plus `- Ergebnis:`.
Blöcke nach Produkt geordnet, innerhalb eines Produkts das Wichtigste zuerst.

```markdown
---
Links: "[[Berufliche Zukunftsplanung]]"
type: career-log
---
# Merlin — Tätigkeiten (CV-Synthese)

# Merlin-Spricht: Erkennung von Straßennamen am Telefon
## Konzeption, Messung und Umsetzung
- Spracherkennung: Trefferquote für Straßennamen in Freiburg von 75,4 % auf 91,8 % gesteigert (Benchmark über 1.238 Straßen)[^e1]
- Evaluation: Messung mit unbekannter Stimme eingeführt; in Rosbach 97,9 % Treffer mit vollständigem Straßenkatalog[^e2]
- Ergebnis: Bürger nennen ihre Straße am Telefon, und der Assistent erkennt sie deutlich zuverlässiger[^e1]

# Dashboard: Krisentelefon
## Konzeption und Umsetzung
- Wissensverwaltung: Dokumente und Websites lassen sich einer einzelnen Krisenlage oder allen Krisenlagen zuordnen[^e3]
- Ergebnis: Krisentelefon als eigenes Produktprofil im Dashboard pflegbar[^e3]

[^e1]: „Measured on 1238 streets: no list 75.4 %, shipped list 91.8 %“ — merlin-spricht, Commit 1a7e9eb, 2026-11-18 (ev-a1a1a1a1a1)
[^e2]: „Rosbach on the hold-out voice: whole catalog (A) 97.9 %“ — merlin-spricht, Commit 2c1a3a5, 2026-11-19 (ev-b2b2b2b2b2)
[^e3]: „feat(krise): documents and websites for only this Lage or for all Lagen“ — merlin-dashboard, PR #926 (ev-c3c3c3c3c3)
```

### Format CV-Kandidaten

Titel `# CV-Kandidaten (Stand YYYY-MM-DD)` mit dem heutigen Datum, dann:
- `## Berufserfahrung: Merlin`: höchstens 4 Punkte für den Merlin-Eintrag im Lebenslauf, ohne `- Ergebnis:`.
- 2–3 Abschnitte `## <Projekt>`: die stärksten Vorhaben für das Zielbild, jeweils mit
  Rollenzeile (Fließtext, keine Überschrift), 3–4 Punkten `- <Aspekt>: …` und `- Ergebnis: …`.
- `## Tech Stack`: eine Zeile mit 5–8 Stichworten, den häufigsten ohne Rauschen (keine Einzelfälle,
  kein Werkzeug-Kleinkram), nach Häufigkeit in den Stack-Feldern, getrennt
  durch ` · `. Zählen:
  `grep -h '^- \*\*Stack\*\*:' /Users/tim/Zettelkasten/_career-log/*Commit-Log.md | sed 's/^- \*\*Stack\*\*: //' | tr ',' '\n' | sed 's/^ *//; s/ *$//' | sort | uniq -c | sort -rn | head -20`

```markdown
# CV-Kandidaten (Stand 2026-12-03)

## Berufserfahrung: Merlin
- Weiterentwicklung und Betrieb einer KI-Plattform für Kommunalverwaltungen, im Einsatz bei über 90 Kommunen[^k1]

## Produktiver KI-Telefonassistent für Kommunalverwaltungen
Verantwortung für Architektur, Zuverlässigkeit und Betrieb
- Spracherkennung: Trefferquote für Straßennamen in Freiburg von 75,4 % auf 91,8 % gesteigert (Benchmark über 1.238 Straßen); in Rosbach 97,9 % mit vollständigem Straßenkatalog[^e1][^e2]
- Krisentelefon: neues Produktprofil für Krisenlagen konzipiert und umgesetzt, vom Datenmodell über Dashboard und Wissensverwaltung bis zur Auswertung[^e3]
- Ergebnis: Telefonassistent im Einsatz bei über 90 Kommunen[^k1]

## Tech Stack
Python · TypeScript · PostgreSQL · LiveKit · Langfuse

[^e1]: „Measured on 1238 streets: no list 75.4 %, shipped list 91.8 %“ — merlin-spricht, Commit 1a7e9eb, 2026-11-18 (ev-a1a1a1a1a1)
[^e2]: „Rosbach on the hold-out voice: whole catalog (A) 97.9 %“ — merlin-spricht, Commit 2c1a3a5, 2026-11-19 (ev-b2b2b2b2b2)
[^e3]: „feat(krise): documents and websites for only this Lage or for all Lagen“ — merlin-dashboard, PR #926 (ev-c3c3c3c3c3)
[^k1]: „im Einsatz bei über 90 Kommunen“ — Kontext.md (kontext)
```

### Ablauf

1. **Entwürfe schreiben** (direkter Datei-Write, absoluter Pfad):
   `/Users/tim/Zettelkasten/_career-log/drafts/Merlin Tätigkeiten.md` und
   `/Users/tim/Zettelkasten/_career-log/drafts/CV-Kandidaten.md`.
2. **Prüfen und korrigieren, bis beide Aufrufe mit Exit 0 enden:**
   - `bash <skill-dir>/scripts/cv-lint.sh --profile taetigkeiten "/Users/tim/Zettelkasten/_career-log/drafts/Merlin Tätigkeiten.md"`
   - `bash <skill-dir>/scripts/cv-lint.sh --profile kandidaten /Users/tim/Zettelkasten/_career-log/drafts/CV-Kandidaten.md`

   Jeder Verstoß ist eine Zeile `<datei>:<zeile>: <regel>: <detail>`. Korrigieren heißt
   umformulieren oder den richtigen Beleg zitieren, nie eine Zahl ohne Quelle stehen
   lassen: Bei `number` die Zahl streichen oder den Beleg zitieren, der sie wörtlich
   enthält; bei `jargon` oder `identifier` fachlich umschreiben (auch Fehlalarme wie „in
   der Lage“); bei `footnote` das Zitat wörtlich aus dem Beleg kopieren oder dem Punkt
   eine Fußnote geben; bei `cap` Punkte bündeln oder kürzen; bei `length` den Punkt auf
   höchstens 220 Zeichen kürzen; bei `code-volume` Zeilen-, Datei- und Commit-Zahlen
   streichen. Exit 2 heißt falscher Aufruf.

   - **Nur Entwurf:** Verlangt der Prompt nur einen Entwurf, endet der Lauf hier.
   - **Freigabe:** Gibt Tim den Entwurf danach frei („Entwurf freigegeben, einsetzen“),
     synthetisierst du nicht neu: Nur die Schritte 3 und 4 laufen, mit den vorhandenen
     Entwürfen. Hat jemand sie seit dem letzten Lint geändert, vorher Schritt 2 wiederholen.
3. **Alte Fassungen archivieren**, falls vorhanden:
   `mv "/Users/tim/Zettelkasten/_career-log/Merlin Tätigkeiten.md" "/Users/tim/Zettelkasten/_career-log/archive/Merlin Tätigkeiten $(date +%Y-%m-%d-%H%M).md"`
   und `mv "/Users/tim/Zettelkasten/_career-log/CV-Kandidaten.md" "/Users/tim/Zettelkasten/_career-log/archive/CV-Kandidaten $(date +%Y-%m-%d-%H%M).md"`
4. **Entwürfe an ihren Platz verschieben:**
   `mv "/Users/tim/Zettelkasten/_career-log/drafts/Merlin Tätigkeiten.md" "/Users/tim/Zettelkasten/_career-log/Merlin Tätigkeiten.md"`
   und `mv /Users/tim/Zettelkasten/_career-log/drafts/CV-Kandidaten.md /Users/tim/Zettelkasten/_career-log/CV-Kandidaten.md`.
