// Derives the tmux pane state for an OpenCode 2 TUI from its plugin context.
//
// Mirrors the TUI's own session-tab badge: a session counts with its whole
// family (root plus subagents); a pending permission or form means "waiting",
// a running member means "working". So does a member's background Code Mode
// script or non-persistent shell, as in the desktop app: an idle agent is
// resumed once that work finishes, while a persistent shell (a dev server)
// outlives the task.
import { basename } from "node:path";

const shownSessionID = (ui) => {
  const route = ui.router.current();
  return route?.type === "session" ? route.sessionID : undefined;
};

export function paneRoots({ data, ui }) {
  const tabIDs = ui.tabs.enabled() ? ui.tabs.list().map((tab) => tab.sessionID) : [];
  return [
    ...new Set([shownSessionID(ui), ...tabIDs].filter(Boolean).map((id) => data.session.root(id))),
  ];
}

const keepsWorking = (job) => job.kind === "codemode" || (job.kind === "shell" && !job.persistent);

export function derivePaneView(
  { data, ui, location },
  isRunning = (id) => data.session.status(id) === "running",
) {
  const shownID = shownSessionID(ui);
  const roots = paneRoots({ data, ui });
  const members = roots.flatMap((root) => {
    const family = data.session.family(root);
    return family.length ? family : [root];
  });

  const pending = (id) =>
    (data.session.permission.list(id)?.length ?? 0) > 0 ||
    (data.session.form.list(id)?.length ?? 0) > 0;
  const state = members.some(pending)
    ? "waiting"
    : members.some(isRunning) || roots.some((root) => data.job.list(root).some(keepsWorking))
      ? "working"
      : "done";

  const shown = shownID ? data.session.get(data.session.root(shownID)) : undefined;
  const directory =
    shown?.location?.directory ?? (location ?? data.location.default()).directory;

  return { state, title: shown?.title ?? "", project: basename(directory) };
}
