// Run: node --test lib/agent-sessions.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { groupAgentSessions } from "./agent-sessions.js";

const DEAD_PID = 666;
const isAlive = (pid) => pid !== DEAD_PID;

function stateDir(files) {
  const dir = mkdtempSync(join(tmpdir(), "agent-sessions-"));
  for (const [id, content] of Object.entries(files)) {
    writeFileSync(join(dir, `${id}.json`), typeof content === "string" ? content : JSON.stringify(content));
  }
  return dir;
}

test("groups the panes by tmux session in tmux order", () => {
  const dir = stateDir({
    1: { pane: "%1", state: "working", title: "Audit", pid: 11 },
    4: { pane: "%4", state: "done", title: "Architektur", pid: 14 },
    5: { pane: "%5", state: "waiting", title: "Kalender", pid: 15 },
  });
  const panes = "%4\tdashboard\topencode\n%5\tdashboard\topencode\n%1\tmerlin\topencode\n";
  assert.deepEqual(groupAgentSessions(panes, dir, isAlive), [
    {
      name: "dashboard",
      sessions: [
        { pane: "%4", state: "done", title: "Architektur" },
        { pane: "%5", state: "waiting", title: "Kalender" },
      ],
    },
    { name: "merlin", sessions: [{ pane: "%1", state: "working", title: "Audit" }] },
  ]);
});

test("skips panes without a live known state", () => {
  const dir = stateDir({
    2: { pane: "%2", state: "working", title: "Abgestürzt", pid: DEAD_PID },
    3: { pane: "%3", state: "idle", title: "Unbekannt", pid: 13 },
    9: { pane: "%9", state: "working", title: "Ohne Fenster", pid: 19 },
  });
  assert.deepEqual(groupAgentSessions("%1\tris\tnvim\n%2\tris\tzsh\n%3\tris\tzsh\n", dir, isAlive), []);
});

test("an unreadable state file hides only its own pane", () => {
  const dir = stateDir({ 1: "", 2: '{"pane":', 3: { pane: "%3", state: "done", title: "Audit", pid: 13 } });
  assert.deepEqual(groupAgentSessions("%1\tris\ta\n%2\tris\tb\n%3\tris\tc\n", dir, isAlive), [
    { name: "ris", sessions: [{ pane: "%3", state: "done", title: "Audit" }] },
  ]);
});

test("titles keep quotes and fall back to the window name", () => {
  const dir = stateDir({
    1: { pane: "%1", state: "done", title: 'Say "hi"', pid: 11 },
    2: { pane: "%2", state: "done", title: "", pid: 12 },
    3: { pane: "%3", state: "done", title: "", pid: 13 },
  });
  const [group] = groupAgentSessions("%1\tris\tzsh\n%2\tris\topencode\n%3\tris\t\n", dir, isAlive);
  assert.deepEqual(
    group.sessions.map((session) => session.title),
    ['Say "hi"', "opencode", "(untitled)"],
  );
});
