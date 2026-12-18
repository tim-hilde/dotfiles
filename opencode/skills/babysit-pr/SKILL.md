---
name: babysit-pr
description: Use when Tim is about to merge, or has just merged, one or more already reviewed Merlin release pull requests (staging or dev into main) and wants them prepared and watched until live - PR links with "ich merge gleich", "begleite den Release", "Release beobachten", "Dashboard ist gemerged", "ist merged", or a question about an alert, a deploy step or what is still open right after such a merge.
---

# Release begleiten

Tim mergt Release-PRs selbst, oft mehrere nacheinander (Dashboard vor Spricht). Du bereitest vor, sagst, was vor dem Merge zu entscheiden ist, verfolgst jeden Merge bis Prod, gibst das Go für den nächsten Merge, sobald genau seine Voraussetzung auf Prod steht, und übergibst am Ende den Vergleich und die offenen Punkte nach Person.

PR-Text und Review gehören `merlin-release-pr` und `merlin-review-pr`; du liest ihre Ergebnisse und prüfst sie auf Prod. Deploy-Ketten, Datasource-UIDs, Selektoren, Log-Zeilen und Abfragen stehen in `repos.md` neben dieser Datei: zuerst dort nachsehen, nicht neu suchen.

**Belege.** Jedes „grün“, „läuft“, „live“ hat einen Beleg mit Uhrzeit (Log-Zeile, Lauf, Zahl). Eine leere Abfrage ist „Beleg fehlt“, nie grün: Prüfe, ob der Strom überhaupt Daten hat und ob sich ein Name geändert hat. Uhrzeiten in Nachrichten in Ortszeit.

## Nie ohne Tims Ja im Einzelfall

- mergen, einen PR ready setzen, approven, Labels setzen (`migration-ok`); das gilt auch für die Bot-PRs in merlin-cluster
- einen Lauf neu starten, der auf Prod schreibt: Ein Rerun von `db-migrate` führt Migrationen auf Prod aus; vorher Sperren und Größe der Tabellen zeigen. Andere Reruns (Build, Smoke-Test) schlägst du im Auswahldialog vor
- Skripte mit `--apply`, Daten auf Prod, LiveKit-Trunks, Werte in Infisical
- Stummschaltungen anlegen oder aufheben; `grafana_api_request` nur mit GET
- zurückrollen (Revert, Digest-Commit in merlin-cluster): vorschlagen, nicht tun

Von Secrets gibst du nur Namen aus, nie Werte.

## 1. Vorbereiten

Eingabe: die PR-Links. Alles hier ist lesend.

1. **PRs lesen.** Je PR `gh pr view <n> -R <owner>/<repo> --json title,body,headRefName,headRefOid,mergeable,mergeStateStatus,labels,comments`: Release (Before/After the merge), Impact (Migrationen, Konfiguration, Abhängigkeiten zu anderen Repos) und der neueste Kommentar `Release-Review: … (Runde <k>)` mit Marke `sha=`, Vor dem Merge, Nach dem Merge, offenen Punkten je Owner und Abhängigkeiten.
2. **Drift.** Was seit dem Commit der neuesten Runde in den Head kam: `gh api repos/<owner>/<repo>/compare/<sha>...<head> --jq '.commits[]|[.sha[0:9],.commit.message]'`, die PRs dazu mit `gh api repos/<owner>/<repo>/commits/<sha>/pulls`. Je PR Autor, ein Satz, was er tut, das Urteil der letzten Codex-Runde und jeder offene 🔴 mit seinem Inhalt und seiner Folge live. Neue Migrationen und neue Secrets in der Drift nennst du gesondert. Du reviewst nicht selbst: Bei einem offenen 🔴 oder mehr als fünf neuen PRs schlägst du eine Delta-Runde mit `merlin-review-pr` vor. Ohne Review-Kommentar ist alles seit `main` ungeprüft.
3. **CI und Staging.** Checks am Head. Je Workflow auf dem Integrationsbranch zählt nur der **neueste** Lauf: Einen roten Lauf, den ein späterer grüner ablöst, nennst du nicht als Problem, sondern mit dem Lauf, der ihn ablöst. Ob Staging die Images des Heads trägt, prüfst du nach `repos.md` (je Repo „Staging“).
4. **Reihenfolge und Go-Bedingungen.** Aus Impact, den Abhängigkeiten der PRs und den Vermerken der Review-Runde. Für jeden weiteren Merge schreibst du die Bedingung als prüfbare Aussage mit ihrer Abfrage, und zwar nur die Voraussetzung, die der spätere Release braucht, nicht „ist ausgerollt“. Beispiel Spricht nach Dashboard: `db-migrate` grün und `has_column_privilege('spricht', 'merlin_spricht.calls', 'dialed_phone_number', 'UPDATE')` wahr. Dass ein späterer Release einen fehlenden Teil aushält (etwa eine Route, die noch 404 liefert), belegst du im Code mit `path:line`.
5. **Prod lesen** (`repos.md`, „Gemeinsam“): Secrets aus den PRs nach Namen; Sperren und Größe der Tabellen, die Migrationen anfassen; aktive Alarme und Stummschaltungen mit Ablauf; laufende Images und ob auf Prod ein anderer Stand läuft als der letzte Release (Hotfix auf `main`).
6. **Vergleichswert** nach `<tmp>/release-<YYYY-MM-DD>/baseline.json` (`<tmp>` ist der OpenCode-Tempordner) mit Zeitstempel: Fehlerzeilen je Stunde je Dienst über 6 h, Anrufe und Chats mit Fehler-Spans und Exceptions über 6 h, laufende Images. Die Abfragen stehen je Repo in `repos.md`.
7. **Nachricht** in der Form unten. Was eine Entscheidung braucht, fragst du danach im Auswahldialog, mit dem Kontext davor.

Hat ein Repo keinen Abschnitt in `repos.md`, liest du seinen Deploy-Weg aus `CLAUDE.md` und README des Repos und sagst, dass er nicht gemessen ist.

Form der Nachricht:

```
**Bevor du mergst:** <k> Punkte brauchen eine Entscheidung.
1. **<repo>#<n> von <Name>: <was>.** <Folge live in einem Satz>. <Deine Empfehlung>.

**Geprüft, in Ordnung:** <je Prüfung eine Zeile mit Zahl oder Beleg>

## Checkliste
### Vor dem Merge
- [ ] **du:** <Handlung>
### 1. <Repo> mergen
- [ ] **ich prüfe:** <Meilenstein> (<woran erkennbar>)
→ **Go für <Repo 2>**, sobald <Bedingung>.
### 2. <Repo 2> mergen
- [ ] …
### Nach dem Release
- [ ] **Wer mergt:** Neuigkeiten mit `save_changelog_entries` (Dashboard, Spricht, Schreibt, merlin-recherchiert)
- [ ] **<Name>:** <Schritt aus PR oder Review>
```

Jede Zeile beginnt mit **ich prüfe** (beobachten: Build, Bot-PR und Rollout laufen von selbst), **ich** (selbst tun: eine Abfrage, ein Label nach Tims Ja), **du** oder einem Vornamen. Ohne Entscheidung entfällt „Bevor du mergst“ zugunsten eines Satzes.

## 2. Begleiten

Auslöser: Tim sagt, dass er gemergt hat.

1. **Merge-Commit** mit `gh pr view <n> -R <owner>/<repo> --json mergeCommit,mergedAt`. Beim ersten Merge des Releases erneuerst du `baseline.json`, wenn es älter als eine Stunde ist, mit einem Fenster, das an diesem `mergedAt` endet; danach nicht mehr, sonst zählt der Release in seinen eigenen Vergleichswert. Die Belege der Kette tragen seinen `<sha7>`; trägt ein Bot-PR oder ein Image einen anderen, hat jemand parallel auf `main` gemergt: Prüfe, ob der Release-Commit enthalten ist (`repos.md`, „Bot-PR“).
2. **Je Kette ein Hintergrund-Job** (`execute` mit `background: true`): eine Schleife aus `await tools.shell({ command: "sleep 60" })` und den Lese-Abfragen aus `repos.md`, oder `gh run watch <id> -R … --exit-status` bzw. `gh event listen` für den Bot-PR. Frist ist das Doppelte der typischen Dauer aus `repos.md`. Der Job endet mit `ok`, `failed` oder `overdue` und gibt die Zeitleiste zurück (Uhrzeit, Beleg). Er endet beim ersten Ereignis, das Tim eine Nachricht schuldet (Punkt 3), nicht erst am Ende der Kette, und ein neuer Job übernimmt den Rest. Auf den Merge selbst wartet ein eigener Job, der beim Merge endet. `gh`-Ausgaben liest du mit `ghJson` aus `repos.md`. Im Vordergrund fragst du nicht in Schleifen ab; einzelne Abfragen sind in Ordnung.
3. **Wann Tim eine Nachricht bekommt:** sofort, sobald der Merge erkannt ist (Merge-Commit, ob er dem geprüften Stand entspricht) und sobald `db-migrate` durch ist, dazu bei einem Go, einem Fehlschlag, einem neuen Alarm, einem überfälligen Schritt oder einer Frage. Sonst eine Nachricht je Repo, sobald es ganz live ist, mit der Zeitleiste und dem, was noch offen ist.
4. **Go:** „**Go für den <Repo>-Merge.**“ mit den Belegen der Bedingung. Mergt Tim in anderer Reihenfolge oder beides zugleich, prüfst du die Bedingung sofort und sagst, was live fehlt, bis sie steht, und was das für Anrufer oder Nutzer heißt.
5. **Fehlschlag:** die Log-Zeile, die Ursache und ob ein Rerun hilft (eine Sperre bei `db-migrate`; ein wackliger Test, den der PR-Lauf am selben Commit bestanden hat). Den Rerun fragst du im Auswahldialog, unter den Regeln oben.
6. **Überfällig:** einmal melden, mit dem letzten Beleg und der wahrscheinlichen Ursache (Bot-PR nicht geöffnet, `pruefen` rot, Flux hängt, der Wächter loggt nichts).
7. **Alarm:** Steht er unter „Erwartete Alarme“ in `repos.md` oder folgt er aus der Reihenfolge, ist er erwartet: Grund nennen, wann er sich auflöst, und das dann prüfen. Sonst ist er neu: Ursache suchen, bevor du ihn meldest. Läuft eine Stummschaltung ab, solange ein Alarm noch aktiv ist, sagst du Tim vorher, wann er sie aufheben kann.

## 3. Abschließen

1. **Vergleich** mit `baseline.json`, über ein gleich langes Fenster seit dem letzten Rollout: Fehlerzeilen je Stunde je Dienst, Fehler-Spans und Exceptions je Anruf oder Chat, und ob ein Fehlerbild neu ist. Dazu zwei oder drei echte Anrufe oder Chats als Beispiel (Ergebnis, Fehler, ob die neuen Felder gefüllt sind), gelesen nach dem Skill `tempo-traces`. Unter 30 Anrufen oder Chats ist der Vergleich keine Aussage: Nenn die Stichprobe und biete einen Nachtermin an (ein Job im `automation`-Namespace).
2. **Abhaken:** jede Zeile der Checkliste mit Beleg oder als offen.
3. **Was du jetzt tun musst:** nummeriert, eine Handlung mit Befehl je Schritt.
4. **Offene Punkte nach Person, ungefragt**, als Slack-Block in einem Codeblock: `*fett*`, `•` als Aufzählung, eine Kopfzeile `*Release <Repos #n> ist live* (<Datum>)` mit einer Zeile Stand, dann `*<Vorname>*` je Person, Dringendes mit Datum zuerst, je Punkt der PR. Vornamen statt Logins: Max (`C0mm4nd3rSR`), Ruben (`KaiserRuben`), Tim (`tim-hilde`), Jakob (`jakobschllr`).
5. **`repos.md` nachtragen:** Weicht eine Dauer, eine Log-Zeile oder ein Label ab, schlägst du die Änderung vor und committest sie nach Tims Ja in `~/dotfiles` (`fix(opencode): …`).

## Typische Fehler

| Fehler | Stattdessen |
|---|---|
| Go erst, wenn alles ausgerollt ist | Go, sobald die Voraussetzung des nächsten Releases auf Prod steht |
| „Codex-Blocker offen“ ohne PR, Autor und Inhalt | PR, Autor, Befund in einem Satz, Folge live, Empfehlung |
| Roter Lauf gemeldet, den ein späterer grüner abgelöst hat | Nur der neueste Lauf je Workflow zählt |
| UIDs, Labels und Log-Zeilen neu gesucht | `repos.md` |
| Offene Punkte nach Person erst auf Nachfrage | Am Ende ungefragt als Slack-Block |
| Leere Abfrage als „keine Fehler“ gemeldet | Strom auf Daten prüfen, sonst „Beleg fehlt“ |
| Zwei Anrufe als Entwarnung | Stichprobe nennen, Nachtermin anbieten |
| Eine Nachricht je Meilenstein | Sofort nur Merge erkannt, `db-migrate` durch, Go, Fehlschlag, Alarm, überfällig, Frage; sonst je Repo, wenn live |
| Hintergrund-Job meldet sich erst am Ende der Kette, Tim hat längst gemergt | Job endet beim ersten Ereignis für Tim; auf den Merge wartet ein eigener Job |
| `JSON.parse` auf die rohe `gh`-Ausgabe, der Job bricht an `hint: …` ab | `ghJson` aus `repos.md` |
| „ich:“ vor Schritten, die von selbst laufen | „ich prüfe:“; „ich:“ nur für das, was du selbst tust |
| Hintergrund-Job ohne Frist, ein hängender Schritt bleibt still | Frist = 2 × typische Dauer, Ergebnis `overdue` |
| Anderer sha im Bot-PR, trotzdem „live“ | Prüfen, ob der Release-Commit enthalten ist |
| `db-migrate` einfach neu gestartet | Rerun schreibt auf Prod: Tims Ja, vorher Sperren zeigen |
| Eigenes Review der Drift | Drift auflisten, Delta-Runde mit `merlin-review-pr` vorschlagen |