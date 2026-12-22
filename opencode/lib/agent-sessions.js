// The live OpenCode panes with the state that plugins/tmux/tui.js writes, grouped by tmux session.

import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { isProcessAlive } from "./tmux-status-reap.js";

export const STATE_DIR = process.env.OC_TMUX_STATE_DIR || join(homedir(), ".cache", "opencode-tmux");
export const PANE_FORMAT = "#{pane_id}\t#{session_name}\t#{window_name}";

const STATES = new Set(["working", "waiting", "done"]);

function readState(dir, pane) {
  try {
    return JSON.parse(readFileSync(join(dir, `${pane.slice(1)}.json`), "utf8"));
  } catch {
    return undefined;
  }
}

export function groupAgentSessions(panes, dir = STATE_DIR, isAlive = isProcessAlive) {
  const groups = new Map();
  for (const line of panes.split("\n").filter(Boolean)) {
    const [pane, name, windowName] = line.split("\t");
    const agent = readState(dir, pane);
    if (!STATES.has(agent?.state) || !isAlive(agent.pid)) continue;
    if (!groups.has(name)) groups.set(name, { name, sessions: [] });
    groups.get(name).sessions.push({ pane, state: agent.state, title: agent.title || windowName || "(untitled)" });
  }
  return [...groups.values()];
}
