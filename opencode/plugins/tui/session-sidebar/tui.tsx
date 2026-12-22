/** @jsxImportSource @opentui/solid */
import { Plugin } from "@opencode/plugin/tui"
import { execFile } from "node:child_process"
import { homedir } from "node:os"
import { join } from "node:path"
import { createMemo, createSignal, For, Show } from "solid-js"
import { groupAgentSessions, PANE_FORMAT, STATE_DIR } from "../../../lib/agent-sessions.js"
import { truncateEnd } from "../../../lib/pull-request.js"
import { watchJsonFiles } from "../../../lib/watch-json-files.js"

// State files report every change except a crashed pane or a moved or renamed window.
const REFRESH_MS = 5_000
// Empty rows between two tmux sessions, and columns that indent an OpenCode session. Whole numbers only.
const GROUP_GAP = 0
const SESSION_INDENT = 2
// Same icons and colors as tmux/agent-fleet.sh.
const STATUS: Record<string, { icon: string; tone: string }> = {
  working: { icon: "\uf04b", tone: "warning" },
  waiting: { icon: "\uf04c", tone: "error" },
  done: { icon: "\uf00c", tone: "success" },
}

const jumpTo = (pane: string) =>
  execFile(join(homedir(), ".config/tmux/agent-switch.sh"), ["--jump", pane], () => {})

const sameGroups = (a: any[], b: any[]) => JSON.stringify(a) === JSON.stringify(b)

function SessionsView(props: { context: any; groups: () => any[] }) {
  const { theme, renderer } = props.context
  const [hovered, setHovered] = createSignal<string>()
  const [titleWidth, setTitleWidth] = createSignal<number>()
  const [view, updateView] = props.context.storage.store("view", { initial: { open: true } })

  const count = createMemo(() => props.groups().reduce((sum, group) => sum + group.sessions.length, 0))
  const collapsible = () => count() > 2

  return (
    <Show when={count() > 0}>
      <box flexDirection="column">
        <box
          flexDirection="row"
          gap={1}
          onMouseDown={() =>
            collapsible() && updateView((draft: any) => void (draft.open = !draft.open)).catch(console.error)
          }
        >
          <Show when={collapsible()}>
            <text fg={theme.text.base}>{view.open ? "▼" : "▶"}</text>
          </Show>
          <text fg={theme.text.base}>
            <b>Sessions</b>
            <Show when={collapsible() && !view.open}>
              <span style={{ fg: theme.text.muted }}>{` (${count()})`}</span>
            </Show>
          </text>
        </box>
        <Show when={!collapsible() || view.open}>
          <For each={props.groups()}>
            {(group: any, index) => (
              <box flexDirection="column" marginTop={index() > 0 ? GROUP_GAP : 0}>
                <text fg={theme.text.base} wrapMode="none" truncate>
                  {group.name}
                </text>
                <For each={group.sessions}>
                  {(session: any) => {
                    const own = session.pane === process.env.TMUX_PANE
                    const title = () => truncateEnd(session.title, titleWidth())
                    return (
                      <box
                        flexDirection="row"
                        gap={1}
                        paddingLeft={SESSION_INDENT}
                        minWidth={0}
                        onMouseOver={() => setHovered(session.pane)}
                        onMouseOut={() => setHovered(undefined)}
                        onMouseUp={() => {
                          // Releasing a text selection over the row also ends in a mouse-up.
                          if (renderer.getSelection()?.getSelectedText()) return
                          jumpTo(session.pane)
                        }}
                      >
                        <text flexShrink={0} fg={theme.text.feedback[STATUS[session.state].tone].base}>
                          {STATUS[session.state].icon}
                        </text>
                        <box
                          flexGrow={1}
                          flexShrink={1}
                          minWidth={0}
                          onSizeChange={function (this: any) {
                            setTitleWidth(this.width)
                          }}
                        >
                          <text
                            fg={own || hovered() === session.pane ? theme.text.base : theme.text.muted}
                            wrapMode="none"
                          >
                            {own ? <b>{title()}</b> : title()}
                          </text>
                        </box>
                      </box>
                    )
                  }}
                </For>
              </box>
            )}
          </For>
        </Show>
      </box>
    </Show>
  )
}

export default Plugin.define({
  id: "local.session-sidebar",
  setup(context: any) {
    if (!process.env.TMUX || !process.env.TMUX_PANE) return

    const [groups, setGroups] = createSignal<any[]>([], { equals: sameGroups })
    const refresh = () =>
      execFile("tmux", ["list-panes", "-a", "-F", PANE_FORMAT], (error, stdout) =>
        error ? console.error(error) : setGroups(groupAgentSessions(stdout)),
      )
    refresh()
    const stopWatching = watchJsonFiles(STATE_DIR, refresh)
    const timer = setInterval(refresh, REFRESH_MS)
    timer.unref?.()

    const releaseSlot = context.ui.slot({
      prepend: "sidebar.content",
      render: () => <SessionsView context={context} groups={groups} />,
    })
    return () => {
      clearInterval(timer)
      stopWatching()
      releaseSlot()
    }
  },
})
