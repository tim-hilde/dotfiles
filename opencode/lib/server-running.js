// The TUI marks a session running on its start event and idle only on its end
// event, and re-reads the server's list of running sessions only after a
// reconnect. When the server loses an end event (for example on a full disk),
// the TUI keeps that session running for good, so the server's list decides.
export const SERVER_CHECK_MS = 5000;

export function watchServerRunning(ctx, intervalMs = SERVER_CHECK_MS) {
  let stale = new Set();
  const startedDuring = new Set();
  let inFlight = false;

  const refresh = async () => {
    if (inFlight) return;
    inFlight = true;
    try {
      startedDuring.clear();
      const before = ctx.data.session.active();
      if (before.length === 0) {
        stale = new Set();
        return;
      }
      const server = await ctx.client.session.active({ signal: AbortSignal.timeout(intervalMs) });
      stale = new Set(before.filter((id) => !(id in server) && !startedDuring.has(id)));
    } catch {
    } finally {
      inFlight = false;
    }
  };

  const off = ctx.data.on("session.execution.started", (event) => {
    startedDuring.add(event.data.sessionID);
    stale.delete(event.data.sessionID);
  });
  const timer = setInterval(refresh, intervalMs);
  timer.unref?.();

  return {
    isRunning: (id) => ctx.data.session.status(id) === "running" && !stale.has(id),
    refresh,
    dispose() {
      clearInterval(timer);
      off();
    },
  };
}

// Jobs have the same gap: the TUI drops a job only on its end event and re-reads its jobs only after a reconnect,
// so a job that died with a service restart stays listed for good. A job that started before the server's answer
// and is missing from it is gone. The server is asked only while the footer has jobs to check.
export function watchServerJobs(ctx, intervalMs = SERVER_CHECK_MS) {
  let checked;
  let asked = false;
  let inFlight = false;

  const refresh = async () => {
    if (inFlight || !asked) return;
    inFlight = true;
    asked = false;
    const since = Date.now();
    try {
      const jobs = await ctx.client.experimental.job.list(
        { status: "running" },
        { signal: AbortSignal.timeout(intervalMs) },
      );
      checked = { since, ids: new Set(jobs.map((job) => job.id)) };
    } catch {
    } finally {
      inFlight = false;
    }
  };

  const timer = setInterval(refresh, intervalMs);
  timer.unref?.();

  return {
    isLive(job) {
      asked = true;
      return !checked || job.time.started >= checked.since || checked.ids.has(job.id);
    },
    refresh,
    dispose() {
      clearInterval(timer);
    },
  };
}