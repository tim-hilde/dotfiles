/** @jsxImportSource @opentui/solid */
import { Plugin } from "@opencode/plugin/tui"
import { execFile } from "node:child_process"
import { createEffect, createMemo, createSignal, For, onCleanup, Show } from "solid-js"
import {
  ciSymbol,
  ciTone,
  findPullRequestUrls,
  findPullRequestUrlsInHistory,
  isPullRequestVisible,
  mergePullRequestUrls,
  pullRequestQueryArgs,
  pullRequestFetcher,
  pullRequestSymbol,
  pullRequestTone,
  reviewSymbol,
  reviewTone,
  showsChecks,
  truncateEnd,
} from "../../../lib/pull-request.js"
import { PR_CACHE_TTL_MS, sharedPullRequestPath, watchSharedPullRequests } from "../../../lib/pr-cache.js"
import { INTEREST_BEAT_MS, ensurePoller, removeInterest, writeInterest } from "../../../lib/pr-poller.js"

const POLL_MS = 30_000
const GITHUB_ICON = "\uf408"

const runGh = (url: string) =>
  new Promise<string>((resolve, reject) => {
    const args = pullRequestQueryArgs(url)
    if (args === undefined) return reject(new Error(`not a pull request url: ${url}`))
    execFile("gh", args, { timeout: 10_000 }, (error, stdout) => (error ? reject(error) : resolve(stdout)))
  })

const openUrl = (url: string) => execFile("open", [url], () => {})

function PullRequestsView(props: {
  context: any
  sessionID: string
  fetchPullRequest: (url: string) => Promise<any>
  historyUrls: (sessionID: string) => Promise<string[]>
  track: (urls: string[]) => void
  sharedChange: () => number
}) {
  const { data, theme } = props.context
  const [history, setHistory] = createSignal<string[]>([])
  const [pullRequests, setPullRequests] = createSignal<any[]>([])
  const [hovered, setHovered] = createSignal<string>()
  const [titleWidth, setTitleWidth] = createSignal<number>()
  const [view, updateView] = props.context.storage.store("view", { initial: { open: true } })

  createEffect(() => {
    const sessionID = props.sessionID
    setHistory([])
    let live = true
    props.historyUrls(sessionID).then((urls) => live && setHistory(urls))
    onCleanup(() => (live = false))
  })

  const urls = createMemo(() =>
    mergePullRequestUrls([...history(), ...findPullRequestUrls(data.session.message.list(props.sessionID))]),
  )

  createEffect(() => {
    props.sharedChange()
    const current = urls()
    props.track(current)
    if (current.length === 0) return setPullRequests([])
    let live = true
    const load = () =>
      Promise.all(current.map(props.fetchPullRequest)).then(
        (list) => live && setPullRequests(list.filter((pr) => pr && isPullRequestVisible(pr))),
      )
    load()
    const poll = setInterval(load, POLL_MS)
    onCleanup(() => {
      live = false
      clearInterval(poll)
    })
  })

  const collapsible = () => pullRequests().length > 2
  const numberWidth = createMemo(() => Math.max(...pullRequests().map((pr: any) => String(pr.number).length + 1)))
  const toneColor = (tone: string) => (tone === "muted" ? theme.text.muted : theme.text.feedback[tone].base)

  return (
    <Show when={pullRequests().length > 0}>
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
            <b>{`${GITHUB_ICON} Pull requests`}</b>
            <Show when={collapsible() && !view.open}>
              <span style={{ fg: theme.text.muted }}>{` (${pullRequests().length})`}</span>
            </Show>
          </text>
        </box>
        <Show when={!collapsible() || view.open}>
          <For each={pullRequests()}>
            {(pr: any) => (
              <box
                flexDirection="row"
                gap={1}
                minWidth={0}
                onMouseOver={() => setHovered(pr.url)}
                onMouseOut={() => setHovered(undefined)}
                onMouseUp={() => openUrl(pr.url)}
              >
                <text flexShrink={0} fg={hovered() === pr.url ? theme.text.base : theme.text.muted} wrapMode="none">
                  {`#${pr.number}`.padEnd(numberWidth())}
                </text>
                <box flexDirection="row" gap={1} flexShrink={0}>
                  <text fg={toneColor(pullRequestTone(pr.kind))}>{pullRequestSymbol(pr.kind)}</text>
                  <Show when={showsChecks(pr)}>
                    <text fg={toneColor(ciTone(pr.ci))}>{ciSymbol(pr.ci)}</text>
                    <text fg={toneColor(reviewTone(pr.review))}>{reviewSymbol(pr.review)}</text>
                  </Show>
                </box>
                <box
                  flexGrow={1}
                  flexShrink={1}
                  minWidth={0}
                  onSizeChange={function (this: any) {
                    setTitleWidth(this.width)
                  }}
                >
                  <text fg={hovered() === pr.url ? theme.text.base : theme.text.muted} wrapMode="none">
                    {truncateEnd(pr.title, titleWidth())}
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
  id: "local.pr-sidebar",
  setup(context: any) {
    const fetchPullRequest = pullRequestFetcher(runGh)
    // The TUI store only holds a recent window of a session; older messages are read once per session from the server.
    const histories = new Map<string, Promise<string[]>>()
    const historyUrls = (sessionID: string) => {
      if (!histories.has(sessionID)) {
        const page = (cursor?: string) =>
          context.client.message.list(
            cursor ? { sessionID, limit: 200, cursor } : { sessionID, limit: 200, order: "desc" },
          )
        histories.set(sessionID, findPullRequestUrlsInHistory(page))
      }
      return histories.get(sessionID)!
    }

    // Keep the shared cache warm while the TUI runs, also when the sidebar is not on screen.
    let lastUrls: string[] = []
    const announce = () => {
      if (lastUrls.length === 0) return removeInterest(process.pid)
      try {
        writeInterest({ pid: process.pid, client: "sidebar", org: false, urls: lastUrls })
        ensurePoller()
      } catch (error) {
        console.error(error)
      }
    }
    const track = (urls: string[]) => {
      const changed = urls.length !== lastUrls.length || urls.some((url, index) => url !== lastUrls[index])
      lastUrls = urls
      if (changed) announce()
    }
    const beat = setInterval(announce, INTEREST_BEAT_MS)
    beat.unref?.()
    const background = setInterval(() => {
      for (const url of lastUrls) void fetchPullRequest(url)
    }, PR_CACHE_TTL_MS)
    background.unref?.()

    const [sharedChange, setSharedChange] = createSignal(0)
    const stopWatching = watchSharedPullRequests((path) => {
      if (lastUrls.some((url) => sharedPullRequestPath(url) === path)) setSharedChange((n) => n + 1)
    })

    const releaseSlot = context.ui.slot({
      append: "sidebar.content",
      render: (props: { sessionID: string }) => (
        <PullRequestsView
          context={context}
          sessionID={props.sessionID}
          fetchPullRequest={fetchPullRequest}
          historyUrls={historyUrls}
          track={track}
          sharedChange={sharedChange}
        />
      ),
    })
    return () => {
      clearInterval(background)
      clearInterval(beat)
      removeInterest(process.pid)
      stopWatching()
      releaseSlot()
    }
  },
})
