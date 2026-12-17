/** @jsxImportSource @opentui/solid */
import { createEffect, createMemo, createSignal, Match, onCleanup, Show, Switch } from "solid-js";
import { useTerminalDimensions } from "@opentui/solid";
import { activityLabel, contextUsage, footerLayout, subagentStarts, usageLabel } from "../../lib/prompt-footer.js";
import { SERVER_CHECK_MS } from "../../lib/server-running.js";
import { createGoal, GoalStatus } from "./goal.jsx";

const TICK_MS = 1000;
const currency = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" });

function PromptFooter(props) {
  const { ctx } = props;
  const { data, theme } = ctx;
  const dimensions = useTerminalDimensions();
  const [hover, setHover] = createSignal(false);
  const [now, setNow] = createSignal(Date.now());
  const timer = setInterval(() => setNow(Date.now()), TICK_MS);
  onCleanup(() => clearInterval(timer));

  const shortcut = (id) => ctx.keymap.shortcuts(id)[0];

  const jobs = createMemo(() => (props.sessionID ? data.job.list(props.sessionID) : []));

  // The TUI drops a job only on its end event and re-reads jobs only after a reconnect, so a job that died with a
  // service restart stays listed for good. While jobs are listed, re-read them so the server's list decides.
  const jobRoot = createMemo(() => (jobs().length > 0 ? data.session.root(props.sessionID) : undefined));
  createEffect(() => {
    const root = jobRoot();
    if (!root) return;
    const timer = setInterval(() => {
      data.job.invalidate(root);
      data.job.sync(root).catch(() => undefined);
    }, SERVER_CHECK_MS);
    onCleanup(() => clearInterval(timer));
  });

  const scripts = createMemo(() => {
    if (!props.sessionID) return undefined;
    const own = jobs().filter((job) => job.kind === "codemode" && job.sessionID === props.sessionID);
    return activityLabel(own.length, "script", own.map((job) => job.time.started), now());
  });

  const subagents = createMemo(() => {
    if (!props.sessionID) return undefined;
    const children = data.session.family(props.sessionID).filter((id) => id !== props.sessionID);
    const starts = subagentStarts(children, {
      isRunning: props.isRunning,
      runStart: props.runStart,
      jobs: jobs(),
      parentID: (id) => data.session.get(id)?.parentID,
    });
    return activityLabel(starts.length, "subagent", starts, now());
  });

  const shells = createMemo(() => {
    if (!props.sessionID) return undefined;
    const own = data.shell.list(ctx.location).filter((shell) => shell.metadata.sessionID === props.sessionID);
    const starts = own.filter((shell) => shell.status === "running").map((shell) => shell.time.started);
    return activityLabel(own.length, "shell", starts, now());
  });

  const usage = createMemo(() => {
    if (!props.sessionID) return { core: [], extras: [] };
    const session = data.session.get(props.sessionID);
    if (!session) return { core: [], extras: [] };
    const context = contextUsage(
      data.session.message.list(props.sessionID),
      data.location.model.list(session.location),
      session.revert?.messageID,
    );
    const cost = data.session.cost(props.sessionID);
    return {
      core: [context ? usageLabel(context) : undefined, cost > 0 ? currency.format(cost) : undefined].filter(Boolean),
      extras: context?.cacheHit === undefined ? [] : [`${context.cacheHit}% cache`],
    };
  });

  const goal = createGoal(ctx, () => props.sessionID);
  const active = () => Boolean(scripts() || subagents() || shells());
  const layout = createMemo(() =>
    footerLayout({ width: dimensions().width, ...usage(), commands: shortcut("command.palette.show") }),
  );

  return (
    <Switch>
      <Match when={props.mode === "normal"}>
        <Switch>
          <Match when={active() || goal() || usage().core.length > 0}>
            <box flexDirection="row" minWidth={0} flexShrink={props.showDetails && layout().usage.length > 0 ? 0 : 1}>
              <Show when={active()}>
                <box
                  flexShrink={0}
                  onMouseOver={() => setHover(true)}
                  onMouseOut={() => setHover(false)}
                  onMouseUp={() => ctx.keymap.dispatch("session.child.first")}
                >
                  <text wrapMode="none" fg={hover() ? theme.text.base : theme.text.muted}>
                    <Show when={shortcut("session.child.first")}>
                      {(key) => <span style={{ fg: theme.text.base }}>{key()} </span>}
                    </Show>
                    {[scripts(), subagents(), shells()].filter(Boolean).join(" · ")}
                  </text>
                </box>
              </Show>
              <Show when={active() && goal()}>
                <text wrapMode="none" flexShrink={0} fg={theme.text.muted}>
                  {" · "}
                </text>
              </Show>
              <GoalStatus ctx={ctx} goal={goal} />
              <Show when={props.showDetails && layout().usage.length > 0}>
                <text wrapMode="none" flexShrink={0} fg={theme.text.muted}>
                  {active() || goal() ? " · " : ""}
                  {layout().usage.join(" · ")}
                </text>
              </Show>
            </box>
          </Match>
          <Match when={props.showDetails && layout().shortcuts}>
            <text flexShrink={0} fg={theme.text.base}>
              {shortcut("agent.cycle")} <span style={{ fg: theme.text.muted }}>agents</span>
            </text>
          </Match>
        </Switch>
        <Show when={props.showDetails && layout().shortcuts}>
          <text wrapMode="none" flexShrink={0} fg={theme.text.base}>
            {shortcut("command.palette.show")} <span style={{ fg: theme.text.muted }}>commands</span>
          </text>
        </Show>
      </Match>
      <Match when={props.mode === "shell"}>
        <text flexShrink={0} fg={theme.text.base}>
          esc <span style={{ fg: theme.text.muted }}>{dimensions().width < 44 ? "shell" : "exit shell mode"}</span>
        </text>
      </Match>
    </Switch>
  );
}

export const promptFooter = (ctx, runStart, isRunning) => (props) => (
  <PromptFooter
    ctx={ctx}
    runStart={runStart}
    isRunning={isRunning}
    sessionID={props.sessionID}
    mode={props.mode}
    showDetails={props.showDetails}
  />
);
