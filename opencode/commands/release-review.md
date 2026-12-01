---
description: Release-Review eines Release-PRs (staging/dev → main), Findings nach Zuständigkeit als PR-Kommentar
agent: build
---

Mache ein Release-Review des Pull Requests `$ARGUMENTS` und poste das Ergebnis als neuen Kommentar unter diesen PR.

## Setup

1. Brich ab, wenn `$ARGUMENTS` keine PR-URL oder PR-Nummer ist. Lies den PR mit `gh pr view`: Die Base muss `main` sein, der Head `staging` oder `dev`.
2. Führe im Repository des PRs `git fetch origin` aus.

## Umfang

- Jede Runde prüft den vollen Diff `origin/main...<head>`.
- Liste die PRs im Diff mit ihren Autoren.

## Frühere Punkte

Lies alle Kommentare auf dem PR, gleich wer sie in welcher Form geschrieben hat: frühere Reviews, Antworten der Zuständigen, Codex-Kommentare. Sammle daraus jeden noch offenen Punkt, dazu die Punkte aus dem letzten Codex-Kommentar jedes PRs im Diff. Prüfe jeden Punkt am Head: erledigt (wodurch: PR, `path:line`) oder offen.

## Review

- Teile den Umfang nach Bereichen auf, zum Beispiel Datenbank, Weiterleitung, UI. Lass jeden Bereich parallel von einem eigenen `reviewer`-Subagenten prüfen und gib ihm die PRs und Dateien des Bereichs. Jeder führt nur die Tests seines Bereichs aus.
- Übernimm einen Befund nur, wenn du ihn im Code am Head bestätigt hast: Auslöser, Pfad durch den Code, falsches Ergebnis.

## Zuständigkeit

Zuständig ist der Autor des PRs, der den betroffenen Code gebracht hat (`git log`, `git blame`), nicht der Reviewer. Gruppiere die Punkte nach `@login`.

## Kommentar

Auf Englisch, in dieser Form:

```markdown
## Release review: <head> to main at `<head_sha9>`

<Scope: the diff, number of files, the PRs with their authors, how many areas were read, which tests ran and their result, which earlier reviews were checked.>

**Verdict: ✅ Ready** or **🔄 Request changes.** <One or two sentences: what blocks the merge and who decides.>

### Before the merge
- [ ] @<login>: <decision or step> (<finding number>)

### Status of the earlier findings
1. <severity> <title>: fixed in #<PR> (`path:line`), or still open under @<login>

### @<login>
#### <Area> (#<PR>)
1. 🔴/🟡/🟢 **<title>**: <problem, scenario, `path:line`, fix, in one paragraph>

### Checked without findings
- <area> (#<PR>): <what was checked>
```

Ein Abschnitt ohne Inhalt wird ein Satz, zum Beispiel „Nothing to decide before the merge.“

## Posten

Vergleiche direkt vor dem Posten den Head des PRs mit dem gelesenen Commit. Ist er weitergerückt, nenne die neuen PRs im Kommentar als nicht geprüft. Poste mit `gh pr comment <N> --body-file <temp-datei>` einen neuen Kommentar und gib den Link aus.
