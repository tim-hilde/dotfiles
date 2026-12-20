export const DONE_SETTLE_MS = 5000;

export function settleState({ last, view, doneSince, now }) {
  if (view.state !== "done") return { state: view.state, doneSince: undefined };
  if (last?.state !== "working" || last.root !== view.root) return { state: "done", doneSince: undefined };
  const since = doneSince ?? now;
  return now - since >= DONE_SETTLE_MS
    ? { state: "done", doneSince: undefined }
    : { state: "working", doneSince: since };
}

export function requestMessage({ kind }) {
  return kind === "permission" ? "Needs permissions" : "Has a question";
}

export function notifyAction(prev, next, { failed }) {
  if (!prev) return undefined;
  if (prev.root !== next.root) return { type: "remove" };
  if (next.state === "working" && prev.state !== "working") return { type: "remove" };
  if (prev.state === "waiting" && next.state === "done") return { type: "remove" };
  if (next.state === "waiting" && (prev.state !== "waiting" || prev.request?.id !== next.request.id))
    return { type: "post", message: requestMessage(next.request) };
  if (prev.state === "working" && next.state === "done")
    return { type: "post", message: failed ? "Failed" : "Done" };
  return undefined;
}

export function isLookingAt({ clients, paneInfo }) {
  const [session, windowActive, paneActive] = paneInfo.trim().split("\t");
  if (windowActive !== "1" || paneActive !== "1") return false;
  return clients
    .split("\n")
    .map((line) => line.split("\t"))
    .some(([flags, clientSession]) => clientSession === session && flags.split(",").includes("focused"));
}

export function clickCommand(pane, home) {
  return `PATH=/opt/homebrew/bin:$PATH '${home}/.config/tmux/agent-switch.sh' --jump '${pane}'; open -b com.mitchellh.ghostty`;
}
