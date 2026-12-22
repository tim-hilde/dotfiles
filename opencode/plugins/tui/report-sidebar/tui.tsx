/** @jsxImportSource @opentui/solid */
import { Plugin } from "@opencode/plugin/tui"
import { execFile } from "node:child_process"
import { createEffect, createMemo, createSignal, For, onCleanup, Show } from "solid-js"
import { truncateEnd } from "../../../lib/pull-request.js"
import { collectReportPaths, listReports, REPORT_CHECK_MS } from "../../../lib/reports.js"
import { findMentionsInHistory, mergeMentions } from "../../../lib/session-mentions.js"

const REPORT_ICON = "\uf15c"

const RIGHT_BUTTON = 2

const openReport = (path: string, button: number) =>
  execFile("open", button === RIGHT_BUTTON ? ["-R", path] : [path], () => {})

const sameList = (a: string[], b: string[]) => a.length === b.length && a.every((item, index) => item === b[index])

function ReportsView(props: {
  context: any
  sessionID: string
  historyPaths: (sessionID: string) => Promise<string[]>
}) {
  const { data, theme } = props.context
  const [history, setHistory] = createSignal<string[]>([])
  const [reports, setReports] = createSignal<any[]>([])
  const [hovered, setHovered] = createSignal<string>()
  const [titleWidth, setTitleWidth] = createSignal<number>()
  const [view, updateView] = props.context.storage.store("view", { initial: { open: true } })

  createEffect(() => {
    const sessionID = props.sessionID
    setHistory([])
    let live = true
    props.historyPaths(sessionID).then((paths) => live && setHistory(paths))
    onCleanup(() => (live = false))
  })

  // Equal lists keep the memo still, so a streaming answer does not read the files on every token.
  const paths = createMemo(
    () => mergeMentions([...history(), ...collectReportPaths(data.session.message.list(props.sessionID))], Infinity),
    [],
    { equals: sameList },
  )

  createEffect(() => {
    const current = paths()
    let live = true
    const load = () => listReports(current).then((list) => live && setReports(list))
    load()
    const check = setInterval(load, REPORT_CHECK_MS)
    onCleanup(() => {
      live = false
      clearInterval(check)
    })
  })

  const collapsible = () => reports().length > 2

  return (
    <Show when={reports().length > 0}>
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
            <b>{`${REPORT_ICON} Reports`}</b>
            <Show when={collapsible() && !view.open}>
              <span style={{ fg: theme.text.muted }}>{` (${reports().length})`}</span>
            </Show>
          </text>
        </box>
        <Show when={!collapsible() || view.open}>
          <For each={reports()}>
            {(report: any) => (
              <box
                flexDirection="row"
                minWidth={0}
                onMouseOver={() => setHovered(report.path)}
                onMouseOut={() => setHovered(undefined)}
                onMouseUp={(event: any) => openReport(report.path, event.button)}
              >
                <box
                  flexGrow={1}
                  flexShrink={1}
                  minWidth={0}
                  onSizeChange={function (this: any) {
                    setTitleWidth(this.width)
                  }}
                >
                  <text fg={hovered() === report.path ? theme.text.base : theme.text.muted} wrapMode="none">
                    {truncateEnd(report.title, titleWidth())}
                  </text>
                </box>
              </box>
            )}
          </For>
        </Show>
      </box>
    </Show>
  )
}

export default Plugin.define({
  id: "local.report-sidebar",
  setup(context: any) {
    // The TUI store only holds a recent window of a session; older messages are read once per session from the server.
    const histories = new Map<string, Promise<string[]>>()
    const historyPaths = (sessionID: string) => {
      if (!histories.has(sessionID)) {
        const page = (cursor?: string) =>
          context.client.message.list(
            cursor ? { sessionID, limit: 200, cursor } : { sessionID, limit: 200, order: "desc" },
          )
        histories.set(sessionID, findMentionsInHistory(page, collectReportPaths, Infinity))
      }
      return histories.get(sessionID)!
    }

    return context.ui.slot({
      append: "sidebar.content",
      render: (props: { sessionID: string }) => (
        <ReportsView context={context} sessionID={props.sessionID} historyPaths={historyPaths} />
      ),
    })
  },
})
