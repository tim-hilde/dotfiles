// Announces which pull requests the sidebar shows to the shared poller (`prs-poll`) and starts it when none runs.
// Same file formats and numbers as src/live.ts in pr-dashboard.

import { spawn } from "node:child_process"
import { mkdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"
import { sharedCacheBase } from "./pr-cache.js"
import { isProcessAlive } from "./tmux-status-reap.js"

export const INTEREST_BEAT_MS = 10_000
const LOCK_LIVE_MS = 30_000
const LOCK_WRITING_MS = 2_000
const START_INTERVAL_MS = 30_000

let lastStart = -Infinity

let startErrorLogged = false

export function writeInterest({ pid, client, org, urls }, now = Date.now(), base = sharedCacheBase()) {
  const directory = join(base, "interest")
  mkdirSync(directory, { recursive: true, mode: 0o700 })
  const path = join(directory, `${pid}.json`)
  const temporary = `${path}.${process.pid}.tmp`
  writeFileSync(
    temporary,
    JSON.stringify({ version: 1, pid, client, updatedAt: new Date(now).toISOString(), org, urls }),
    { mode: 0o600 },
  )
  renameSync(temporary, path)
}

export function removeInterest(pid, base = sharedCacheBase()) {
  try {
    rmSync(join(base, "interest", `${pid}.json`), { force: true })
  } catch (error) {
    console.error(error)
  }
}

export function readLock(base = sharedCacheBase(), now = Date.now()) {
  const path = join(base, "poller.lock")
  try {
    const lock = JSON.parse(readFileSync(path, "utf8"))
    if (
      Number.isInteger(lock?.pid) &&
      Number.isFinite(Date.parse(lock?.startedAt ?? "")) &&
      Number.isFinite(Date.parse(lock?.beatAt ?? ""))
    )
      return lock
  } catch {}
  try {
    if (now - statSync(path).mtimeMs < LOCK_WRITING_MS) return { writing: true }
  } catch {}
  return undefined
}

export function lockIsLive(lock, now, alive = isProcessAlive) {
  if (!lock) return false
  if (lock.writing) return true
  return alive(lock.pid) && now - Date.parse(lock.beatAt) < LOCK_LIVE_MS
}

export function startPoller(command = "prs-poll") {
  const child = spawn(command, [], { detached: true, stdio: "ignore", cwd: homedir() })
  child.on("error", (error) => {
    if (startErrorLogged) return
    startErrorLogged = true
    console.error("prs-poll could not be started", error)
  })
  child.unref()
}

export function ensurePoller(now = Date.now(), base = sharedCacheBase(), start = startPoller) {
  if (lockIsLive(readLock(base, now), now)) return
  const sinceStart = now - lastStart
  if (sinceStart >= 0 && sinceStart < START_INTERVAL_MS) return
  lastStart = now
  start()
}
