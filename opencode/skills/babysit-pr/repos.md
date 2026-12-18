# Deploy-Ketten und Abfragen

Werte gemessen vom 16. bis 18.12.2026. Loki, Prometheus und Tempo rechnen in UTC; die Helfer geben Ortszeit (Europe/Berlin) aus, Zeitfenster bleiben Unix-Sekunden. Weicht ein Wert ab (Dauer, Log-Zeile, Label), melde das und trage ihn nach dem Release hier nach.

## Gemeinsam

Datasource-UIDs: `prometheus`, `loki-merlin-cluster` (Dashboard, Schreibt, Identity), `loki-spricht-prod`, `loki-spricht-staging`, `tempo`, `alertmanager`. Cluster-Label in Prometheus: `merlin-cluster`, `spricht-prod`, `spricht-staging`.

Helfer für `execute` (nur lesend; `grafana_api_request` nur mit GET):

```js
const g = tools["merlin-grafana"];
const nowS = () => Math.floor(Date.now() / 1000);
const local = d => new Date(d).toLocaleString("de-DE", { timeZone: "Europe/Berlin", dateStyle: "short", timeStyle: "short" });
const pq = async expr => (await g.query_prometheus({ datasourceUid: "prometheus", expr, queryType: "instant", endTime: "now" })).data ?? [];
const loki = async (uid, path) => { const r = await g.grafana_api_request({ endpoint: `/api/datasources/proxy/uid/${uid}/loki/api/v1/${path}` }); if (r.status !== 200) throw new Error(`loki ${uid} ${r.status}`); return r.data.data.result; };
const logs = async (uid, sel, secs, limit = 40) => {
  const out = [];
  for (const s of await loki(uid, `query_range?query=${encodeURIComponent(sel)}&start=${nowS() - secs}&end=${nowS()}&limit=${limit}&direction=backward`))
    for (const [ts, line] of s.values) { let m = line; try { const j = JSON.parse(line); m = j.log ?? j.message ?? line; } catch {} out.push(`${new Date(Number(ts) / 1e6).toLocaleTimeString("de-DE", { timeZone: "Europe/Berlin" })} ${String(m).replace(/\x1b\[[0-9;]*m/g, "").slice(0, 240)}`); }
  return out.sort();
};
const linesIn = async (uid, sel, range = "6h") => Number((await loki(uid, `query?query=${encodeURIComponent(`sum(count_over_time(${sel} [${range}]))`)}&time=${nowS()}`))[0]?.value?.[1] ?? 0);
const traces = async (q, startS, endS, spss = 3) => { const r = await g.grafana_api_request({ endpoint: `/api/datasources/proxy/uid/tempo/api/search?q=${encodeURIComponent(q)}&limit=1000&spss=${spss}&start=${startS}&end=${endS}` }); if (r.status !== 200) throw new Error(`tempo ${r.status}`); return r.data.traces ?? []; };
const alerts = async () => (await g.grafana_api_request({ endpoint: "/api/datasources/proxy/uid/alertmanager/api/v2/alerts?active=true&silenced=true&inhibited=true" })).data.map(a => `${a.labels.alertname} ${a.labels.cluster ?? "-"} ${a.status.state} seit ${local(a.startsAt)}`);
const ghJson = async (cmd, fallback) => { const out = (await tools.shell({ command: `{ ${cmd} ; } 2>/dev/null` })).output; const i = out.search(/[\[{]/); try { return i < 0 ? fallback : JSON.parse(out.slice(i)); } catch { return fallback; } };
const silences = async () => (await g.grafana_api_request({ endpoint: "/api/datasources/proxy/uid/alertmanager/api/v2/silences" })).data.filter(s => s.status.state === "active").map(s => `${s.id} bis ${local(s.endsAt)} ${s.matchers.map(m => `${m.name}=${m.value}`).join(",")}`);
```

`tools.shell` gibt stdout und stderr zusammen zurück, und `gh` hängt Hinweise an (`hint: if you need to wait …`): `gh`-JSON nur über `ghJson` lesen (18.12.: zwei Jobs brachen sonst sofort ab). `gh event listen` verpasst, was vor seinem Start geschah: den Zustand vor und direkt nach dem Start lesen.

Eine leere Antwort ist kein „0“, solange nicht feststeht, dass der Strom Daten hat: `linesIn(uid, '{namespace="<ns>"}')` daneben abfragen. Keycloak loggt wenig (17.12.: 1.672 Zeilen in 7 Tagen).

**Laufende Images:** `pq('count by (cluster, namespace, container, image_spec) (kube_pod_container_info{namespace="<ns>"})')`. Im merlin-cluster steht nur der Digest im `image_spec`; den erwarteten Digest liest du aus `apps/<app>/<env>/images.yaml` auf merlin-cluster `main` (`gh api repos/Merlin-Digital-Solutions/merlin-cluster/contents/apps/<app>/<env>/images.yaml --jq .content | base64 -d`). Spricht trägt den Tag (`prod-<sha7>@sha256:…`). Neustarts: `pq('sum by (pod) (increase(kube_pod_container_status_restarts_total{namespace="<ns>"}[30m])) > 0')`.

**Bot-PR in merlin-cluster** (Dashboard, Schreibt, Identity, merlin-recherchiert): Absender `app/merlin-cluster-deploy`, Branch `digest/<app>-<env>`, Auto-Merge nach dem Check `pruefen`. Finden: `gh pr list -R Merlin-Digital-Solutions/merlin-cluster --head digest/<app>-prod --state all --limit 1 --json number,title,state,createdAt,mergedAt,url`. Der Titel nennt den Commit (`… image from <repo> <sha7>`); ist es nicht der Merge-Commit des Releases, prüfe mit `gh api repos/Merlin-Digital-Solutions/<repo>/compare/<release_sha>...<sha7> --jq .status` (`ahead` oder `identical`: enthalten). Warten im Hintergrund: `gh event listen --resource <url> --event com.github.pull_request.state.changed.v1 --timeout <Frist>`, Frist das Doppelte der Dauer des Bot-PRs beim Repo (Dashboard 32m, Schreibt 26m, Identity 2h, merlin-recherchiert 30m). Nie approven, mergen oder Labels setzen.

**Prod-DB nur lesend.** Aus dem Checkout `~/code/merlin/merlin-dashboard` (dort liegt `.infisical.json`):

```bash
T="${TMPDIR%/}/opencode"; mkdir -p "$T"
cat > "$T/prodq.sh" <<'EOF'
printf '%s' "$DB_CA" > "$T/prod-ca.pem"
export PGSSLROOTCERT="$T/prod-ca.pem" PGUSER="$USERNAME" PGPASSWORD="$PASSWORD" PGOPTIONS='-c default_transaction_read_only=on'
psql "$DB_CONNECTION" -X -A -F ' | ' -f "$T/prodq.sql"
EOF
T="$T" infisical run --silent --env=prod --path=/merlin-overarching/readonly -- sh "$T/prodq.sh"
```

Bausteine für `prodq.sql` (keine temporären Views, der Modus verbietet sie):
- Recht: `select has_column_privilege('spricht', 'merlin_spricht.calls', 'dialed_phone_number', 'UPDATE');`. Prüfe genau das Recht, das die Migration vergibt: `spricht` hat dort nur UPDATE, INSERT und SELECT sind `f`.
- Spalte oder Tabelle: `select attname from pg_attribute where attrelid = 'public.spricht_configs'::regclass and attname = 'speech_rate' and not attisdropped;` und `select to_regclass('public.pbx_connections');`. Nicht `information_schema.columns`: Es zeigt nur Spalten, die `readonly` lesen darf, und meldet eine vorhandene Spalte als fehlend.
- Größe: `select relname, reltuples::bigint, pg_size_pretty(pg_total_relation_size(oid)) from pg_class where relname in ('calls', …);`
- Sperren: `select c.relname, l.mode, l.granted from pg_locks l join pg_class c on c.oid = l.relation where c.relname in ('calls', …) and l.mode like '%Exclusive%';`. Vor einer Migration mit ACCESS EXCLUSIVE alle Modi abfragen, auch `AccessShareLock`. `readonly` sieht die Sperren aller Logins, aber nicht `xact_start` und `query` fremder Sitzungen, also nicht, wie lange eine Sperre schon steht: direkt vor dem Merge 6× im Abstand von 15 s abfragen (18.12.: der Scraper hielt auf `documents_mapping` nur kurze Sperren, 1 von 6 Abfragen).
- `readonly` darf `forms`, `form_fields` und `document_expiry_rules` nicht lesen (18.12.): Abfragen darauf sind ein Schritt für Tim.

**Secrets nur nach Namen**, aus dem Checkout des Repos: `infisical secrets --env=prod --path=<pfad> -o json | jq -r '.[].secretKey'`. Werte nie ausgeben.

**Tempo:** Fenster in Sekunden; Anrufe und Chats nach Release zählen und Fehler-Spans sammeln wie unten je Repo. Lesen einzelner Anrufe nach dem Skill `tempo-traces`.

## merlin-dashboard

Head `staging`. Ein Merge auf `main` startet `db-migrate` (nur wenn Migrationen dabei sind), `Cluster image`, `migrations-in-order` und `warm-cache`.

| Schritt | Woran erkennbar | Dauer am 16.12. / 18.12. |
|---|---|---|
| `db-migrate` | `gh run list -R Merlin-Digital-Solutions/merlin-dashboard --branch main --workflow db-migrate --limit 1 --json databaseId,status,conclusion`; Log: `gh run view <id> -R … --log \| grep -E 'applying\|ERROR\|lock'`, je Migration eine Zeile `applying <datei>.sql` | 45 s für 11 Migrationen / 58 s für 7 |
| `Cluster image` | Lauf grün, öffnet den Bot-PR | 8 min / 6 min |
| Bot-PR `digest/dashboard-prod` | gemergt nach `pruefen` | 16 min / 12 min |
| Flux rollt aus | `dashboard-web` 2 und `dashboard-jobs` 4 Pods in `dashboard-prod` auf dem Digest aus `apps/dashboard/prod/images.yaml`, `kube_deployment_status_replicas_available{namespace="dashboard-prod"}` | 3 min / 4 min |
| Jobs laufen | `logs("loki-merlin-cluster", '{namespace="dashboard-prod"} \|= "run finished"', 900)` mit `"status":"succeeded"` | nächster Takt des Jobs |

Gesamt 27 min (16.12.) bzw. 22 min (18.12.) vom Merge bis zu den neuen Pods. Zwischen `db-migrate` und den neuen Pods laufen die alten Pods gegen das neue Schema.

Vor dem Merge: Das Label `migration-ok` startet `db-migration` neu, mit `pgtap` (18.12.: 21 min) und `data-layer` (9 min); so lange bleibt der PR `BLOCKED`. Tims Ja zum Label deshalb früh erfragen, nicht direkt vor dem Merge. Ein neuer Merge nach `staging` entfernt das Label wieder.

Fehlerzeilen: `` '{namespace="dashboard-prod"} |~ `level\\\\?":\\\\?"(error|fatal)`' `` (16.12. vor dem Release: 1–2 je Stunde, `trpc call failed :: aborted`).

Staging: Bot-PR `digest/dashboard-staging`, Namespace `dashboard-staging`.

Wenn es hakt: `db-migrate` bricht an einer Sperre ab (`lock timeout`): ein Rerun führt die Migrationen auf Prod aus, also erst Tims Ja, vorher Sperren und Größe der Tabellen zeigen. `pruefen` rot: Log zeigen, Tim entscheidet. Rückweg: Revert auf `main`; eine Migration geht dabei nicht zurück (README des Repos, Rollback-Grenze).

## merlin-spricht

Head `staging`. Kein Flux für Agent und Brücke: Der Wächter (`merlin-deploy` in `merlin` auf `spricht-prod`) fragt GHCR alle 2 min nach neuen `prod-*`-Tags und rollt aus. Logs: `logs("loki-spricht-prod", '{namespace="merlin"} |= "waechter:"', 900)`.

| Schritt | Woran erkennbar | Dauer am 16.12. |
|---|---|---|
| `Build image` (Tests und Build) | Lauf grün, Tag `prod-<sha7>` | 13 min (18.12.: 12,5 min) |
| PgBouncer, nur wenn `infra/k8s/pgbouncer/` sich ändert | Flux, nicht der Wächter: `kube_pod_container_info{cluster="spricht-prod",namespace="merlin",container="pgbouncer"}` mit dem neuen Tag auf beiden Pods | 18.12.: 3 min nach dem Merge, vor dem Agent |
| Wächter rollt den Agent aus | `waechter: prod prod-<alt> -> prod-<sha7>@sha256:<12> (image.yml-Lauf <id>), config … rolle aus`, dann `waechter: prod laeuft jetzt auf prod-<sha7>` | 1 min bis zum Takt, 3,5 min Rollout |
| Startprüfung | `{namespace="merlin"} \|= "[PREFLIGHT]"`: `alle 7 essenziellen Dienste ok`, `call-tables    ok` | mit dem neuen Pod |
| Agent bereit | `kube_pod_container_info{cluster="spricht-prod",namespace="merlin",container="agent"}` mit `prod-<sha7>`; `kube_deployment_status_replicas_available{cluster="spricht-prod",deployment="merlin-agent"}`; der alte Worker loggt `draining worker` und hält laufende Anrufe bis 1800 s | |
| `Build sip-bridge image` (mit Smoke-Test) | Lauf grün | 5 min |
| Wächter rollt die Brücke aus | `waechter: prod Brücke Kandidat prod-<sha7> wartet — DaemonSet nicht eingeschwungen` (solange nicht beide Pods bereit sind), dann `waechter: prod Brücke <alt> -> prod-<sha7>@sha256:<12> (…), rolle aus`, dann `waechter: prod Brücke läuft jetzt auf prod-<sha7>` | 2 min ohne Anrufe, bis 35 min mit Anrufen |
| Brücke übergibt | `logs("loki-spricht-prod", '{namespace="merlin-sip"} \|~ "handover result\|fip takeover\|bridge config"', 900)`: `"result": "released"`; `bridge config applied` mit `connections`; `fip takeover` nur beim Kaltstart oder Ausfall | |

Abgleich Cluster gegen Repo: `./infra/merlin diff prod sip-bridge` im Checkout `~/code/merlin/merlin-spricht` (flux über mise); Exit 0 heißt keine Abweichung.

Fehlerzeilen: `` '{namespace="merlin"} |~ `(?i)"level": ?"error"| ERROR `' `` in `loki-spricht-prod`.

Vergleichswert und Vergleich in Tempo (Fenster `s`..`e` in Sekunden):

```js
const base = 'resource.service.name = "merlin-spricht" && resource.deployment.environment = "prod"';
const roots = await traces(`{ ${base} && name = "agent_session" } | select(span.langfuse.release)`, s, e, 1);
const errs = await traces(`{ ${base} && span.langfuse.observation.level = "ERROR" } | select(name, span.langfuse.observation.status_message)`, s, e, 20);
const exc = await traces(`{ ${base} && event:name = "exception" } | select(name)`, s, e, 20);
```

Release je Anruf steht in `span.langfuse.release` (`prod-<sha7>@sha256:<12>`). 16.12., 6 h vor dem Release: 436 Anrufe, 7 mit Fehler-Spans (5× `tevis_api GET /concerns`, je 1× Timeout Azure Search und Azure OpenAI), 19 mit Exceptions (`request_transfer`, `guard.missing_final`).

Erwartete Alarme:
- `SprichtKapazitaetsbodenAmMorgenAusgeblieben` ist jeden Abend ab 16:00 aktiv und wird nur werktags 07:45–09:00 gemeldet; nicht vom Release.
- `SprichtSipBrueckeOhneDashboard`, solange das Dashboard die Route der Brücke noch nicht ausliefert: Die Brücke loggt `bridge config failed` mit `reason: HTTP 404` und versucht es weiter. Löst sich nach dem Dashboard-Rollout.
- `SprichtSipKeineAktiveBruecke` vor dem ersten `fip takeover`, `SprichtSipUebernahme` beim ersten `fip takeover` eines Kaltstarts. Löst sich nach 30 min; Stummschaltungen erst danach aufheben, sonst kommt er als neues Ereignis.

Staging: `logs("loki-spricht-staging", '{namespace="merlin"} |= "waechter:"', 900)` zeigt `staging laeuft auf staging-<sha7>` und `staging Brücke läuft auf staging-<sha7>`.

Wenn es hakt: Der Smoke-Test der Brücke ist wacklig (16.12.: `ast_channel_get_by_name: name must be provided`, `Not enough buffer space`): mit dem PR-Lauf am selben Commit vergleichen, Rerun im Auswahldialog. Der Agent startet nicht (`[PREFLIGHT]` mit Fehler): meist fehlt eine Spalte oder ein Recht aus dem Dashboard-Release.

## merlin-schreibt

Head `dev`. Zwei Wege ab `main`, beide laufen:
- Azure App Service `merlin-api` (bestehende Kommunen) über `Merlin-API in Production`; 11.12.: 8 min. Seine Umgebung sind die App Settings in Azure, die von hier nicht lesbar sind: Ein neuer Schlüssel im Release ist ein Schritt für Tim, „not checked“.
- Cluster: `Cluster image` (11.12.: 2 min) → Bot-PR `digest/schreibt-prod` (11.12.: 13 min) → Deployment `schreibt` (1 Pod, Container `server`) in `schreibt-prod`.

`Tests` läuft auf `main` daneben und hält keinen Deploy auf (11.12. rot, beide Wege trotzdem live).

Logs sind Text ohne Level. Fehlerzeilen: `'{namespace="schreibt-prod"} |~ "(?i)\\\\b(error|fehler)\\\\b"'` (17.12.: 0 in 6 h bei 4.732 Zeilen). Azure-Logs sind nicht in Loki.

Tempo: `resource.service.name = "merlin-schreibt" && resource.deployment.environment = "prod"`, Wurzel `chat.userTurn` (ein Trace je Nachricht), Fehler mit `status = error`. Azure meldet sich mit `resource.merlin.plattform = "azure"` (17.12. abends: 0 in 6 h, nicht weiter geprüft).

Staging: `dev` → Bot-PR `digest/schreibt-staging`, Namespace `schreibt-staging`; Azure `merlin-preview`.

Erwartete Alarme und Dauer bis zum ersten Chat: noch nicht gemessen.

## merlin-identity

Head `staging`. Ein Merge ist ein Deploy des Realms.

| Schritt | Woran erkennbar | Dauer am 11.12. |
|---|---|---|
| `Identity image` (baut Keycloak- und Realm-Image) | Lauf grün | 7–10 min |
| Bot-PR `digest/identity-prod` (`apps/identity/prod/images.yaml`, Titel `identity-prod: images from merlin-identity <sha7>`) | gemergt nach `pruefen` | 12 min bis 1 h |
| Flux rollt aus | Deployment `keycloak` (2 Pods) in `identity-prod` auf dem neuen Digest | |
| Realm-Import | Job `keycloak-realm`: `pq('kube_job_status_succeeded{namespace="identity-prod",job_name="keycloak-realm"}')` und `kube_job_status_completion_time`; scheitert laut, wenn eine Variable fehlt | 1,5 min nach dem Bot-PR |

Fehlerzeilen: `'{namespace="identity-prod"} |~ " ERROR "'`; Anmeldefehler `'{namespace="identity-prod"} |~ "(LOGIN_ERROR|REFRESH_TOKEN_ERROR)"'`. Wenig Verkehr, kleine Zahlen.

Staging: Namespace `identity-staging`, `https://id-staging.hallomerlin.de`.

Rückweg: den Digest-Commit in merlin-cluster zurücknehmen; nur vorschlagen.

## merlin-recherchiert

Head `staging`. Ein Merge auf `main` startet `Cluster image` und `CI Tests`; `CI Tests` hält keinen Deploy auf. Einen Migrations-Workflow gibt es nicht: `ris-migrate` läuft als Init-Container in jedem Pod und wendet neue Migrationen beim Rollout an. Die alten Pods laufen danach kurz gegen das neue Schema, deshalb sind die Migrationen rückwärtsverträglich.

| Schritt | Woran erkennbar | Dauer am 18.12. |
|---|---|---|
| `Cluster image` | `gh run list -R Merlin-Digital-Solutions/merlin-recherchiert --branch main --workflow "Cluster image" --limit 1 --json databaseId,status,conclusion`; öffnet am Ende den Bot-PR | 1,5 min |
| Bot-PR `digest/ris-prod` (`apps/ris/prod/images.yaml`, Titel `ris-prod: image from merlin-recherchiert <sha7>`) | gemergt nach `pruefen` | 13 min (10.–17.12.: 10–15 min) |
| Flux rollt aus | `ris-mcp` 2, `ris-worker` 1, `ris-admin` 1 Pod in `ris-prod` auf dem Digest aus `apps/ris/prod/images.yaml`; `kube_deployment_status_replicas_available{namespace="ris-prod"}` | 1 min |
| Migrationen | je neuer Pod `ris_migrate: angewandt: <n> Migration(en)` in Loki; Prod-DB `select count(*), max(applied_at) from schema_migrations;` | mit den Pods |
| Läufe | `logs("loki-merlin-cluster", '{namespace="ris-prod"} \|= "ris-lauf:"', 86400)`: `ris-lauf: ERFOLG <Kommune> run=<id>`; der Nachtlauf startet um 03:30 Berlin | nächster Lauf |

Gesamt 16 min vom Merge bis zu den neuen Pods. `ris-worker` startet mit `Recreate` neu und bricht einen laufenden Lauf ab: vor dem Merge offene Läufe prüfen (unten) und nicht während des Nachtlaufs mergen.

Logs: Die Zeile der App steht als JSON im Feld `log` der Loki-Zeile, der Pod-Name im Feld `container_name`. Ein Stream-Label `container` gibt es nicht; nach Pod gruppieren mit `| json container_name="container_name"`. Loki-Abfragen höchstens 24 h.
- Fehlerzeilen: `'{namespace="ris-prod"} |~ "level[^a-zA-Z]{1,8}(ERROR|CRITICAL)"'` (18.12., 6 h vor dem Release: 0 bei 540 Zeilen).
- MCP-Aufrufe, eine Zeile je Tool-Call (`mcp_server/audit.py`): `'{namespace="ris-prod"} |~ "[^_]duration_ms"'`, mit Fehler zusätzlich `!~ "status[^a-z]{1,8}ok"` (18.12., 6 h vor dem Release: 25, davon 13 `search`, 10 `fetch`, 2 `get_paper_history`, alle `ok`). Unter 30 Aufrufen ist der Vergleich keine Aussage; der erste echte Test ist der Nachtlauf mit allen Kommunen.
- ris sendet keine Traces, Tempo entfällt.

**Prod-DB nur lesend**, aus dem Checkout `~/code/merlin/ris-mvp` (dort liegt `.infisical.json`):

```bash
T="${TMPDIR%/}/opencode"; mkdir -p "$T"
infisical run --env=prod --path=/merlin-ris --silent -- sh -c 'CA=$(mktemp); printf "%s" "$DB_CA" > "$CA"; PGSSLMODE=verify-full PGSSLROOTCERT="$CA" PGOPTIONS="-c default_transaction_read_only=on -c statement_timeout=60000" psql -X -A -F " | " "$DB_CONNECTION" -f "$1"; rm -f "$CA"' _ "$T/risprod.sql"
```

Bausteine für `risprod.sql`:
- Offene Läufe, vor dem Merge: `select r.run_id, m.name, r.trigger, r.status, r.started_at from pipeline_run r join municipality m using (municipality_id) where r.status in ('queued', 'running');`
- Personensichten und Master-Keys: `select m.name, k.created_at, v.state, v.last_error from rim_master_key k join ris_view v using (municipality_id) join municipality m using (municipality_id) where v.state <> 'revoked';` (18.12.: nur Stemwede, Sicht `active`).
- Erstabrufe seit dem Rollout: `select count(*) from pipeline_run where trigger = 'view_initial' and queued_at > '<Rollout>';`

Erwartete Alarme:
- `RisLaufFehlgeschlagen` (ris-staging) und `RisLaufInProdFehlgeschlagen` (ris-prod) je Kommune und Stufe, aus der Zeile `ris-lauf: FEHLER`. Die Regel wertet stündlich ein 2-h-Fenster aus; ein Alarm bleibt also bis zu 3 h nach der Zeile stehen. Den Fehler zeigt `{namespace="ris-staging"} |= "ris-lauf: FEHLER"` im Feld `error`. 18.12.: Karben auf Staging, „Antwort ist kein OParl-JSON (text/html, Seitentitel „Wartungsarbeiten“)“, nicht vom Release.
- `RisLaeufeInProdSindStumm` nach 26 h ohne `ris-lauf: ERFOLG` oder `WARNUNG` vom Worker.

Staging: Merge auf `staging` → `Cluster image` → Bot-PR `digest/ris-staging`, Namespace `ris-staging` (18.12.: Pods 2 min nach dem Bot-PR).

Wenn es hakt: Ändert ein Release die Bindung des Master-Keys (`PURPOSE` in `views/crypto.py`), kann der Worker den gespeicherten Key nicht mehr lesen. Dann den Key nach dem Rollout im Prod-Dashboard neu hinterlegen, vor 03:30, sonst setzt der Nachtlauf die Sicht auf `suspended` (18.12.: 2 min nach dem Rollout hinterlegt, Sicht blieb `active`, kein Erstabruf). Rückweg: den Digest-Commit in merlin-cluster zurücknehmen; nur vorschlagen. Migrationen gehen dabei nicht zurück.