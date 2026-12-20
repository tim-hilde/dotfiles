import {
  writeFileSync,
  readFileSync,
  readdirSync,
  renameSync,
  mkdirSync,
  rmSync,
} from "node:fs";
import { execFile } from "node:child_process";
import { join } from "node:path";
import { homedir } from "node:os";
import { derivePaneView, paneRoots } from "../../lib/tmux-pane-view.js";
import { reapStale, isProcessAlive } from "../../lib/tmux-status-reap.js";
import { watchServerRunning, SERVER_CHECK_MS } from "../../lib/server-running.js";

const STATE_DIR =
  process.env.OC_TMUX_STATE_DIR || join(homedir(), ".cache", "opencode-tmux");
// Polled rather than event-driven: switching the TUI to an idle session emits
// no server event, yet changes the pane's title and state.
const POLL_MS = 1000;
const MAX_TITLE_LEN = 64;

const windowTitle = (title) =>
  title.replace(/[\r\n\t]+/g, " ").trim().slice(0, MAX_TITLE_LEN);

export default {
  id: "tmux",
  setup(ctx) {
    const pane = process.env.TMUX_PANE;
    if (!pane || !process.env.TMUX) return;

    const id = pane.replace(/^%/, "");
    const file = join(STATE_DIR, `${id}.json`);
    const tmpFile = join(STATE_DIR, `${id}.${process.pid}.tmp`);

    try {
      mkdirSync(STATE_DIR, { recursive: true });
    } catch {}
    try {
      reapStale({
        dir: STATE_DIR,
        readdir: readdirSync,
        readFile: (f) => readFileSync(f, "utf8"),
        rm: rmSync,
        isAlive: isProcessAlive,
      });
    } catch {}

    const server = watchServerRunning(ctx);
    // The TUI drops a job only on its end event and re-reads jobs only after a
    // reconnect, so a job that died with a service restart stays listed for
    // good. While jobs are listed, re-read them so the server's list decides.
    let jobsCheckedAt = 0;
    const syncJobs = () => {
      const recheck = Date.now() - jobsCheckedAt >= SERVER_CHECK_MS;
      if (recheck) jobsCheckedAt = Date.now();
      for (const root of paneRoots(ctx)) {
        if (recheck && ctx.data.job.list(root).length > 0) ctx.data.job.invalidate(root);
        ctx.data.job.sync(root).catch(() => {});
      }
    };

    let last = {};
    const tick = () => {
      let view;
      try {
        syncJobs();
        view = derivePaneView(ctx, server.isRunning);
      } catch {
        return;
      }
      if (
        view.state === last.state &&
        view.title === last.title &&
        view.project === last.project
      )
        return;
      const titleChanged = view.title !== last.title;
      last = view;

      try {
        writeFileSync(
          tmpFile,
          JSON.stringify({
            pane,
            state: view.state,
            title: view.title,
            project: view.project,
            pid: process.pid,
            updatedAt: Date.now(),
          }),
        );
        renameSync(tmpFile, file);
      } catch {}

      const title = windowTitle(view.title);
      if (titleChanged && title) {
        execFile("tmux", ["rename-window", "-t", pane, title], () => {});
      }
    };

    const timer = setInterval(tick, POLL_MS);
    timer.unref?.();

    let disposed = false;
    const cleanup = () => {
      if (disposed) return;
      disposed = true;
      clearInterval(timer);
      server.dispose();
      process.off("exit", cleanup);
      try {
        rmSync(file);
      } catch {}
    };
    process.once("exit", cleanup);

    tick();
    return cleanup;
  },
};
