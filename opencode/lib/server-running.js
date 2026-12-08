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
      if (!server || typeof server !== "object") return;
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