---
name: tempo-traces
description: Use when working with traces of Merlin's merlin-spricht (phone calls) or merlin-schreibt (chat) in Grafana Tempo - a Grafana Explore or trace link, a trace ID, a call or chat session ID, debugging why a call or chat failed or was slow, reading what the caller said or which prompt the model got, or counting how often something happens in production.
---

# Tempo traces (Merlin)

Traces of merlin-spricht and merlin-schreibt live in Grafana Tempo behind https://grafana.hallomerlin.de. Read them with the `merlin-grafana` MCP tools inside `execute` (datasource UID `tempo`).

**Core rule: a full trace never leaves the script.** One trace is 0.2–1.6 MB. Fetch, filter and summarize inside one `execute` and return only the summary; long attribute values go to files. Code Mode has no imports, no `new Function` and no `process`: paste the recipe function into each script.

## Facts

| What | Value |
|---|---|
| Services | `resource.service.name` = `merlin-spricht` (calls, Python/livekit) or `merlin-schreibt` (chat, Node) |
| Environment | `resource.deployment.environment` = `prod` or `staging` |
| Root spans | call: `agent_session` (a transferred call has two; some traces lose their root span); chat: one trace per user turn, root `chat.userTurn` |
| Session IDs | call: `span.langfuse.session.id`; chat: `span.session.id` (one trace per turn). A ticket's `links.grafana` is an Explore link (merlin-dashboard `main`) or the Traces plugin page `/a/merlin-traces-app/session/<spricht\|schreibt>/<id>?from=&to=` (merlin-dashboard `staging` since 2026-12-14); recipe 1 reads both |
| Trace-level attrs (repeated on every span) | `langfuse.trace.name` ("<Kommune> - sip_call"), `municipality.short_name`, `langfuse.release`, `langfuse.trace.tags` |
| Problems | OTel status is usually `unset`. Look at `langfuse.observation.level` (WARNING/ERROR), `langfuse.observation.status_message`, `exception` events, and spans `network.timeout.<dep>` / `network.connection.<dep>` (`langfuse.observation.metadata.dependency`, `.error_type`, `.operation`, `.attempt`) |
| Scores | spans named `merlin.score` (`merlin.score.name`, `merlin.score.value`), e.g. `Call Outcome`, `Tool Errors` |
| LLM calls | spricht `llm_request`: `gen_ai.system_instructions`, `gen_ai.input.messages`, `gen_ai.output.messages`, `gen_ai.usage.*`, and `gen_ai.tool.definitions` (the tools offered to the model; compare it across a call's `llm_request` spans to see when tools disappeared). schreibt `llm.synthesis` / `llm.toolRouting` / `llm.queryRewrite`: system prompt in `langfuse.observation.metadata.instructions`, `langfuse.observation.input/output`; `llm.synthesis` input is only the tool output, the history is behind `langfuse.observation.metadata.previous_response_id` |
| Redaction | calls without recording consent (tag `consent:denied`) carry `[REDACTED - NO CONSENT]` instead of caller and prompt text, and instead of `gen_ai.tool.definitions`: there you can see only whether a request offered tools, not which |
| Retention | 30 days. Prod traces exist from 2026-12-10 (partial that day); earlier days have no data, which is not the same as zero cases |
| Search limits | one search covers at most 168 h; a proxy search can time out once, so retry it |

## One call or chat: workflow

1. Find the traces (recipe 1).
2. Summarize each trace (recipe 2) and pick the suspect spans: flagged spans, long durations, gaps between turns.
3. Inspect a suspect span (recipe 3). Read the files it writes only as far as needed.
4. Map the span name to source: `git grep` the span name in the repo (`network.*` spans come from `report_network_failure`, `agent/observability/network_failures.py` in merlin-spricht).
5. End with two lists: **in our control (code)** and **external / vendor / infra** (timeouts, outages, rate limits). Never patch code around an infra symptom without naming it as infra first.

## Recipe 1: find traces from a link, trace ID or session ID

```js
const g = tools["merlin-grafana"];
const DAY = 864e5, STEP = 167 * 36e5; // windows under Tempo's 168 h limit
const SESSION_ATTR = { spricht: "span.langfuse.session.id", schreibt: "span.session.id" };
const toMs = (v, now = Date.now()) => {
  if (/^\d+$/.test(v)) return Number(v);
  const m = /^now(?:-(\d+)([smhdw]))?$/.exec(v);
  if (m) return now - (m[1] ? m[1] * { s: 1e3, m: 6e4, h: 36e5, d: DAY, w: 7 * DAY }[m[2]] : 0);
  const t = Date.parse(v);
  if (Number.isNaN(t)) throw new Error(`cannot read the link's time "${v}": ask for absolute start and end times`);
  return t;
};
// kind: "call" or "chat", only needed for a bare session ID
async function findTraces(input, kind) {
  if (/^[0-9a-f]{16,32}$/i.test(input)) return [{ traceID: input.padStart(32, "0") }];
  let query, from = Date.now() - 30 * DAY, to = Date.now();
  if (input.startsWith("http")) {
    const url = new URL(input);
    const session = /^\/a\/merlin-traces-app\/session\/([^/]+)\/([^/]+)$/.exec(url.pathname);
    if (session) {
      if (!SESSION_ATTR[session[1]]) throw new Error(`unknown app "${session[1]}" in the link`);
      query = `{ ${SESSION_ATTR[session[1]]} = ${JSON.stringify(decodeURIComponent(session[2]))} }`;
      if (url.searchParams.has("from") && url.searchParams.has("to")) { from = toMs(url.searchParams.get("from")); to = toMs(url.searchParams.get("to")); }
    } else {
      const pane = Object.values(JSON.parse(url.searchParams.get("panes")))[0];
      const q = pane.queries[0];
      if (q.queryType === "traceqlSearch") throw new Error("link from Grafana's Search tab: open it in the TraceQL tab and copy the link again");
      const text = (q.query ?? "").trim();
      if (q.queryType === "traceId" || /^[0-9a-f]+$/i.test(text)) return [{ traceID: text.padStart(32, "0") }];
      query = text; from = toMs(pane.range.from); to = toMs(pane.range.to);
    }
  } else {
    query = `{ ${SESSION_ATTR[kind === "chat" ? "schreibt" : "spricht"]} = ${JSON.stringify(input)} }`;
  }
  const found = new Map();
  for (let end = to; end > from; end -= STEP) {
    const start = Math.max(from, end - STEP);
    const r = await g.grafana_api_request({ endpoint: `/api/datasources/proxy/uid/tempo/api/search?q=${encodeURIComponent(query)}&limit=1000&spss=1&start=${Math.floor(start / 1000)}&end=${Math.ceil(end / 1000)}` });
    if (r.status !== 200) throw new Error(`search ${r.status}: ${JSON.stringify(r.data).slice(0, 200)}`);
    const list = r.data.traces ?? [];
    if (list.length >= 1000) throw new Error(`1000 traces between ${new Date(start).toISOString()} and ${new Date(end).toISOString()}: narrow the query or the range`);
    for (const t of list) found.set(t.traceID, t);
  }
  return [...found.values()]
    .map(t => ({ traceID: t.traceID.padStart(32, "0"), start: new Date(Number(BigInt(t.startTimeUnixNano) / 1000000n)).toISOString(), root: t.rootTraceName ?? "(root span missing)", ms: t.durationMs }))
    .sort((a, b) => a.start.localeCompare(b.start));
}
return await findTraces("<link, trace ID or session ID>", "call");
```

## Span loader (paste above recipe 2 or 3)

`get_tempo_trace` returns flat spans for some traces and nested OTLP for others (often long or transferred calls); the loader turns both into one shape.

```js
const g = tools["merlin-grafana"];
async function loadSpans(traceID) {
  const t = await g.get_tempo_trace({ datasourceUid: "tempo", trace_id: traceID });
  const ms = nanos => Number(BigInt(nanos) / 1000n) / 1000;
  const spans = t.spans ?? t.trace.services.flatMap(svc => svc.scopes.flatMap(sc => sc.spans.map(s => ({
    id: s.spanId, parentId: s.parentSpanId, name: s.name, serviceName: svc.serviceName,
    startTimeMs: ms(s.startTimeUnixNano), durationMs: s.durationMs,
    status: s.status?.code === "STATUS_CODE_ERROR" ? "error" : "unset", statusMessage: s.status?.message,
    attributes: { ...Object.fromEntries(Object.entries(svc.resource ?? {}).map(([k, v]) => [`resource.${k}`, v])), ...s.attributes },
    events: (s.events ?? []).map(e => ({ name: e.name, timeMs: ms(e.timeUnixNano), attributes: e.attributes })),
  }))));
  if (t.status === "PARTIAL") spans.partial = t.message ?? "Tempo returned only part of this trace";
  return spans;
}
```

## Recipe 2: summarize a trace

Prints a header (service, environment, Kommune, session, release, tags, scores by name) and the span tree with start offset, duration, model and tokens, tool names, input preview and problem flags. Folds runs of three or more identical quiet siblings, hides `*_run` spans and score spans. About 3 KB for a chat turn and about 5 KB per minute of a call (48 KB for a 10-minute call): for a call over 5 minutes, write the summary to a file and read it in parts.

```js
async function summarize(traceID) {
  const spans = await loadSpans(traceID);
  const A = s => s.attributes ?? {};
  const first = k => spans.map(s => A(s)[k]).find(v => v != null);
  const t0 = Math.min(...spans.map(s => s.startTimeMs));
  const t1 = Math.max(...spans.map(s => s.startTimeMs + s.durationMs));
  const cut = (v, n) => String(v).replace(/\s+/g, " ").slice(0, n);
  const flags = s => {
    const a = A(s), f = [];
    if (s.status === "error") f.push(s.statusMessage ? `STATUS=error "${cut(s.statusMessage, 100)}"` : "STATUS=error");
    if (["WARNING", "ERROR"].includes(a["langfuse.observation.level"])) f.push(a["langfuse.observation.level"]);
    if (a["langfuse.observation.status_message"]) f.push(`"${cut(a["langfuse.observation.status_message"], 100)}"`);
    for (const e of s.events ?? []) if (e.name === "exception") f.push(`exception "${cut(e.attributes?.["exception.message"] ?? "", 100)}"`);
    return f;
  };
  const detail = s => {
    const a = A(s);
    if (a["gen_ai.tool.name"]) return `tool=${a["gen_ai.tool.name"]}`;
    if (a["gen_ai.usage.input_tokens"] != null) return `${a["gen_ai.request.model"] ?? ""} in=${a["gen_ai.usage.input_tokens"]} out=${a["gen_ai.usage.output_tokens"]}`;
    const input = a["langfuse.observation.input"];
    return input ? `in=${cut(input, 60)}` : "";
  };
  const hidden = s => s.name === "merlin.score" || s.name.endsWith("_run");
  const ids = new Set(spans.map(s => s.id));
  const kids = new Map();
  for (const s of spans) if (!hidden(s)) {
    const p = ids.has(s.parentId) ? s.parentId : "ROOT"; // spans whose parent never arrived become roots
    if (!kids.has(p)) kids.set(p, []);
    kids.get(p).push(s);
  }
  const lines = [];
  const walk = (list, depth) => {
    list.sort((x, y) => x.startTimeMs - y.startTimeMs);
    const groups = new Map();
    for (const s of list) { if (!groups.has(s.name)) groups.set(s.name, []); groups.get(s.name).push(s); }
    for (const s of list) {
      const same = groups.get(s.name);
      if (same.length > 2 && same.every(x => !flags(x).length && !kids.has(x.id))) {
        if (same[0] === s) lines.push(`${"  ".repeat(depth)}${s.name} ×${same.length} first=+${Math.round(s.startTimeMs - t0)}ms max=${Math.round(Math.max(...same.map(x => x.durationMs)))}ms`);
        continue;
      }
      lines.push(`${"  ".repeat(depth)}${s.name} +${Math.round(s.startTimeMs - t0)}ms ${Math.round(s.durationMs)}ms ${[detail(s), ...flags(s)].filter(Boolean).join(" ")}`.trimEnd());
      if (kids.has(s.id)) walk(kids.get(s.id), depth + 1);
    }
  };
  walk(kids.get("ROOT") ?? [], 0);
  const scores = new Map();
  for (const s of spans.filter(x => x.name === "merlin.score")) {
    const k = A(s)["merlin.score.name"];
    if (!scores.has(k)) scores.set(k, []);
    scores.get(k).push(A(s)["merlin.score.value"]);
  }
  const scoreText = [...scores].map(([k, v]) => v.length === 1 ? `${k}=${cut(v[0], 40)}` : `${k}×${v.length} avg=${Math.round(v.reduce((a, b) => a + Number(b), 0) / v.length)}`).join("; ");
  return [
    `trace ${traceID} ${spans[0].serviceName} env=${first("resource.deployment.environment")} ${new Date(t0).toISOString()} ${Math.round(t1 - t0)}ms spans=${spans.length}${spans.partial ? ` PARTIAL: ${spans.partial}` : ""}`,
    `name=${first("langfuse.trace.name") ?? "-"} kommune=${first("municipality.short_name") ?? "-"} session=${first("langfuse.session.id") ?? first("session.id")} release=${first("langfuse.release") ?? "-"}`,
    `tags=${first("langfuse.trace.tags") ?? "-"}`,
    `scores: ${scoreText || "-"}`,
    ...lines,
  ].join("\n");
}
return await summarize("<trace ID>");
```

## Recipe 3: inspect one span (LLM call, tool call, failure)

Prints every attribute of the nth span with that name (`-1` = last). Values over 300 characters go to `$TMPDIR/opencode/tempo/<trace>/<span>-<attribute>.txt`; the output shows path, size and the first 120 characters. Read a file with `read` and `offset`/`limit`, never whole. Writing files from `execute` needs edit permission: agents without it (plan, explore, reviewer) get `Permission denied: edit`, so run this recipe from a session that may edit.

```js
const TMP = (await tools.shell({ command: 'printf %s "$TMPDIR"' })).output.replace(/\/?$/, "/") + "opencode/tempo";
async function inspectSpan(traceID, spanName, nth = -1) {
  const spans = await loadSpans(traceID);
  const hits = spans.filter(s => s.name === spanName).sort((a, b) => a.startTimeMs - b.startTimeMs);
  const s = hits.at(nth);
  if (!s) return `no span ${spanName} (found ${hits.length})`;
  const lines = [`${s.name} #${hits.indexOf(s) + 1}/${hits.length} id=${s.id} ${Math.round(s.durationMs)}ms status=${s.status}${s.statusMessage ? ` "${s.statusMessage.slice(0, 300)}"` : ""}${spans.partial ? ` (trace PARTIAL: ${spans.partial})` : ""}`];
  for (const [k, v] of Object.entries(s.attributes ?? {}).sort()) {
    const text = typeof v === "string" ? v : JSON.stringify(v);
    if (text.length <= 300) { lines.push(`  ${k} = ${text}`); continue; }
    const path = `${TMP}/${traceID}/${s.id}-${k}.txt`;
    await Bun.write(path, text);
    lines.push(`  ${k} = [${text.length} chars → ${path}] ${text.slice(0, 120).replace(/\s+/g, " ")}`);
  }
  return lines.join("\n");
}
return await inspectSpan("<trace ID>", "llm.synthesis");
```

## Recipe 4: count calls or chats with a matching span

TraceQL metrics (`query_tempo_metrics … | count_over_time()`) count **spans**, not traces: one call with two `network.timeout.azure_search` spans counts twice. To count calls or chats, count distinct traces from the search, per day:

```js
const g = tools["merlin-grafana"];
async function countTraces(selector, fromIso, toIso) {
  const DAY = 864e5, end = Date.parse(toIso), traces = new Map(), byDay = {};
  for (let s = Date.parse(fromIso); s < end; s += DAY) {
    const q = encodeURIComponent(`${selector} | select(name)`);
    const r = await g.grafana_api_request({ endpoint: `/api/datasources/proxy/uid/tempo/api/search?q=${q}&limit=1000&spss=100&start=${Math.floor(s / 1000)}&end=${Math.ceil(Math.min(s + DAY, end) / 1000)}` });
    if (r.status !== 200) throw new Error(`search ${r.status}: ${JSON.stringify(r.data).slice(0, 200)}`);
    const list = r.data.traces ?? [];
    if (list.length >= 1000) throw new Error(`1000 traces on ${new Date(s).toISOString()}: use shorter windows`);
    byDay[new Date(s).toISOString().slice(0, 10)] = list.length;
    for (const t of list) {
      const names = traces.get(t.traceID.padStart(32, "0")) ?? new Set();
      for (const ss of t.spanSets ?? [t.spanSet]) for (const sp of ss?.spans ?? []) names.add(sp.name);
      traces.set(t.traceID.padStart(32, "0"), names);
    }
  }
  const byName = {};
  for (const names of traces.values()) for (const n of names) byName[n] = (byName[n] ?? 0) + 1;
  return { traces: traces.size, byName, byDay, examples: [...traces.keys()].slice(0, 3) };
}
return await countTraces('{ resource.service.name = "merlin-spricht" && resource.deployment.environment = "prod" && name = "<span name>" }', "<from ISO>", "<to ISO>");
```

A day with 0 is only "no cases" if that day has data. Check coverage with the root span per day, e.g. `query_tempo_metrics({ datasourceUid: "tempo", type: "instant", query: '{ resource.service.name = "merlin-spricht" && resource.deployment.environment = "prod" && name = "agent_session" } | count_over_time()', start, end })`, and say "no data in Tempo" for days without root spans.

## Common mistakes

| Mistake | Instead |
|---|---|
| `search_tempo_traces` for counting or listing: it stops at 20 traces without saying so | proxy search with `limit=1000` (recipes 1 and 4) |
| Reporting `count_over_time()` as the number of calls | count distinct traces (recipe 4) |
| Re-fetching and re-querying the full trace for every question | summarize once, then inspect only the suspect spans |
| Reporting 0 for days before 2026-12-10 or older than 30 days | say there is no data in Tempo for those days |
| Using a 31-character trace ID from a search result | pad to 32 characters |

## Bulk analysis

For analyses over many days or thousands of traces, use the repo clients instead of ad-hoc scripts: merlin-spricht `analyse/tempo_client.py`, merlin-schreibt `server-merlin/scripts/tempo_grafana.py` (token: `infisical run --env=prod --path=/merlin-grafana/<person> -- …`).