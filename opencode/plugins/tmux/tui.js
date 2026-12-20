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
import { settleState, notifyAction, isLookingAt, clickCommand } from "../../lib/pane-notify.js";
import { postNotification, removeNotification } from "../../lib/mac-notifier.js";

const STATE_DIR =
  process.env.OC_TMUX_STATE_DIR || join(homedir(), ".cache", "opencode-tmux");
// Polled rather than event-driven: switching the TUI to an idle session emits
// no server event, yet changes the pane's title and state.
const POLL_MS = 1000;
const MAX_TITLE_LEN = 64;

const windowTitle = (title) =>
  title.replace(/[\r\n\t]+/g, " ").trim().slice(0, MAX_TITLE_LEN);

const tmuxOutput = (args) =>
  new Promise((resolve, reject) =>
    execFile("tmux", args, (error, stdout) => (error ? reject(error) : resolve(stdout))),
  );

const failureMessage = ({ code, error }) => {
  if (code === 3) return "macOS erlaubt „OpenCode“ keine Mitteilungen (Systemeinstellungen → Mitteilungen).";
  if (code === null) return "Benachrichtigung fehlgeschlagen (Code Zeitüberschreitung)";
  return `Benachrichtigung fehlgeschlagen (Code ${code})${error ? `: ${error}` : ""}`;
};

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

    const group = `opencode-tmux-${pane}`;
    const failed = new Set();
    const offFailed = ctx.data.on("session.execution.failed", (event) =>
      failed.add(event.data.sessionID),
    );
    const offStarted = ctx.data.on("session.execution.started", (event) =>
      failed.delete(event.data.sessionID),
    );

    let disposed = false;
    let posted = false;
    let toasted = false;
    let removals = 0;
    let latestPost = 0;

    const paneContext = async () => {
      try {
        const [clients, paneInfo] = await Promise.all([
          tmuxOutput(["list-clients", "-F", "#{client_flags}\t#{client_session}"]),
          tmuxOutput([
            "display-message",
            "-p",
            "-t",
            pane,
            "#{session_name}\t#{window_active}\t#{pane_active}",
          ]),
        ]);
        return { looking: isLookingAt({ clients, paneInfo }), session: paneInfo.split("\t")[0] };
      } catch {
        return { looking: false, session: "OpenCode" };
      }
    };

    const post = async (message, view) => {
      const seen = removals;
      const postID = ++latestPost;
      const { looking, session } = await paneContext();
      if (looking) return;
      if (disposed || seen !== removals) return;
      posted = true;
      const result = await postNotification({
        group,
        title: session,
        subtitle: view.title,
        message,
        execute: clickCommand(pane, homedir()),
      });
      if (seen !== removals && postID === latestPost) removeNotification(group);
      if (result.code === 0 || toasted) return;
      toasted = true;
      ctx.ui.toast.show({
        variant: "error",
        title: "Mac-Benachrichtigung",
        message: failureMessage(result),
      });
    };

    const remove = () => {
      removals++;
      if (!posted) return;
      posted = false;
      removeNotification(group);
    };

    let last;
    let doneSince;
    const tick = () => {
      let view;
      try {
        syncJobs();
        view = derivePaneView(ctx, server.isRunning);
      } catch {
        return;
      }
      const settle = settleState({ last, view, doneSince, now: Date.now() });
      doneSince = settle.doneSince;
      const settled = { ...view, state: settle.state };
      const prev = last;
      last = settled;

      if (
        settled.state !== prev?.state ||
        settled.title !== prev?.title ||
        settled.project !== prev?.project
      ) {
        try {
          writeFileSync(
            tmpFile,
            JSON.stringify({
              pane,
              state: settled.state,
              title: settled.title,
              project: settled.project,
              pid: process.pid,
              updatedAt: Date.now(),
            }),
          );
          renameSync(tmpFile, file);
        } catch {}

        const title = windowTitle(settled.title);
        if (settled.title !== prev?.title && title) {
          execFile("tmux", ["rename-window", "-t", pane, title], () => {});
        }
      }

      const action = notifyAction(prev, settled, { failed: failed.has(settled.root) });
      if (action?.type === "post") post(action.message, settled).catch(() => {});
      else if (action?.type === "remove") remove();
    };

    const timer = setInterval(tick, POLL_MS);
    timer.unref?.();

    const cleanup = () => {
      if (disposed) return;
      disposed = true;
      clearInterval(timer);
      server.dispose();
      offFailed();
      offStarted();
      if (posted) removeNotification(group);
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
