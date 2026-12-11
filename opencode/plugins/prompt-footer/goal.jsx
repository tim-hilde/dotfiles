/** @jsxImportSource @opentui/solid */
import { createEffect, createSignal, on, onCleanup, Show } from "solid-js";
import { goalDetails, goalLabel } from "../../lib/prompt-footer.js";

// Mirrors @opencode/schema/goal's Goal.Definition; the client only reads the id and the method and event names.
const GOAL_RPC = { id: "opencode.goal", methods: { get: {} }, events: { changed: {} } };

// The goal `/goal` set on a session: fetched when the session changes or the server reconnects (changes published
// meanwhile were missed), and kept current from the goal plugin's `changed` events.
export function createGoal(ctx, sessionID) {
  const [goal, setGoal] = createSignal();
  const rpc = ctx.client.rpc(GOAL_RPC);
  // A change that arrives while a fetch is in flight is newer than its reply, so each change or fetch takes a turn.
  let turn = 0;
  const load = (id) => {
    const current = ++turn;
    const directory = ctx.data.session.get(id)?.location.directory;
    // A server without the goal plugin answers with an error, and the session shows no goal.
    void rpc.get({ sessionID: id }, directory ? { location: { directory } } : undefined).then(
      (next) => {
        if (current === turn && sessionID() === id) setGoal(next ?? undefined);
      },
      () => undefined,
    );
  };
  onCleanup(
    rpc.events.on("changed", (event) => {
      if (event.data.sessionID !== sessionID()) return;
      turn++;
      setGoal(event.data.goal ?? undefined);
    }),
  );
  onCleanup(
    ctx.data.on("server.connected", () => {
      const id = sessionID();
      if (id) load(id);
    }),
  );
  createEffect(
    on(sessionID, (id) => {
      setGoal(undefined);
      if (id) load(id);
    }),
  );
  return goal;
}

function goalColor(theme, goal) {
  if (goal.status === "paused") return theme.text.feedback.warning.base;
  if (goal.status === "complete") return theme.text.feedback.success.base;
  return theme.text.muted;
}

export function GoalStatus(props) {
  const [hover, setHover] = createSignal(false);
  return (
    <Show when={props.goal()}>
      {(goal) => (
        <box
          flexShrink={0}
          onMouseOver={() => setHover(true)}
          onMouseOut={() => setHover(false)}
          onMouseUp={() => props.ctx.ui.dialog.alert({ title: "Goal", message: goalDetails(goal()) })}
        >
          <text wrapMode="none" fg={hover() ? props.ctx.theme.text.base : goalColor(props.ctx.theme, goal())}>
            ◎ {goalLabel(goal())}
          </text>
        </box>
      )}
    </Show>
  );
}
