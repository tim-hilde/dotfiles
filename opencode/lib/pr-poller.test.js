import { mock, test } from "node:test"
import assert from "node:assert/strict"
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, utimesSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { ensurePoller, lockIsLive, readLock, removeInterest, startPoller, writeInterest } from "./pr-poller.js"

const NOW = Date.parse("2026-12-15T10:00:00Z")

const withBase = (run) => {
  const base = mkdtempSync(join(tmpdir(), "pr-poller-"))
  try {
    return run(base)
  } finally {
    rmSync(base, { recursive: true, force: true })
  }
}

const writeLock = (base, lock) => writeFileSync(join(base, "poller.lock"), typeof lock === "string" ? lock : JSON.stringify(lock))

test("writes the same interest format as prs", () =>
  withBase((base) => {
    const urls = ["https://github.com/o/r/pull/1"]
    writeInterest({ pid: 42, client: "sidebar", org: false, urls }, NOW, base)
    assert.equal(
      readFileSync(join(base, "interest", "42.json"), "utf8"),
      '{"version":1,"pid":42,"client":"sidebar","updatedAt":"2026-12-15T10:00:00.000Z","org":false,"urls":["https://github.com/o/r/pull/1"]}',
    )
  }))

test("a failing interest write throws", () =>
  withBase((base) => {
    mkdirSync(join(base, "interest", "42.json"), { recursive: true })
    assert.throws(() => writeInterest({ pid: 42, client: "sidebar", org: false, urls: [] }, NOW, base))
  }))

test("removes an interest file and tolerates a missing one", () =>
  withBase((base) => {
    writeInterest({ pid: 42, client: "sidebar", org: false, urls: [] }, NOW, base)
    removeInterest(42, base)
    assert.equal(existsSync(join(base, "interest", "42.json")), false)
    assert.doesNotThrow(() => removeInterest(42, base))
  }))

test("removing an interest file never throws", () =>
  withBase((base) => {
    mkdirSync(join(base, "interest", "42.json"), { recursive: true })
    const logged = mock.method(console, "error", () => {})
    try {
      assert.doesNotThrow(() => removeInterest(42, base))
      assert.equal(logged.mock.callCount(), 1)
    } finally {
      logged.mock.restore()
    }
  }))

test("reads the lock prs writes", () =>
  withBase((base) => {
    writeLock(base, { pid: 7, startedAt: "2026-12-15T10:00:00.000Z", beatAt: "2026-12-15T10:00:00.000Z" })
    const lock = readLock(base)
    assert.equal(lockIsLive(lock, NOW + 5_000, () => true), true)
    assert.equal(lockIsLive(lock, NOW + 31_000, () => true), false)
    assert.equal(lockIsLive(lock, NOW + 5_000, () => false), false)
  }))

test("a broken lock is dead, unless it is being written right now", () =>
  withBase((base) => {
    const path = join(base, "poller.lock")
    const touch = (ageMs) => utimesSync(path, new Date(NOW - ageMs), new Date(NOW - ageMs))
    writeLock(base, "kaputt")
    touch(500)
    assert.equal(lockIsLive(readLock(base, NOW), NOW, () => true), true)
    touch(5_000)
    assert.equal(lockIsLive(readLock(base, NOW), NOW, () => true), false)
    assert.equal(lockIsLive(readLock(join(base, "missing"), NOW), NOW, () => true), false)
  }))

test("a lock without a valid pid, startedAt or beatAt is unreadable", () =>
  withBase((base) => {
    const iso = "2026-12-15T10:00:00.000Z"
    const path = join(base, "poller.lock")
    for (const lock of [
      { pid: "x", startedAt: iso, beatAt: iso },
      { pid: 7, beatAt: iso },
      { pid: 7, startedAt: iso },
      { pid: 7, startedAt: "no date", beatAt: iso },
    ]) {
      writeLock(base, lock)
      utimesSync(path, new Date(NOW - 5_000), new Date(NOW - 5_000))
      assert.equal(readLock(base, NOW), undefined)
      utimesSync(path, new Date(NOW - 500), new Date(NOW - 500))
      assert.equal(lockIsLive(readLock(base, NOW), NOW, () => true), true)
    }
  }))

test("a lock with pid 0 is not alive", () =>
  withBase((base) => {
    writeLock(base, { pid: 0, startedAt: "2026-12-15T10:00:00.000Z", beatAt: "2026-12-15T10:00:00.000Z" })
    assert.equal(lockIsLive(readLock(base, NOW), NOW), false)
  }))

test("ensurePoller starts only without a live lock", () =>
  withBase((base) => {
    let starts = 0
    const start = () => void (starts += 1)
    ensurePoller(NOW, base, start)
    assert.equal(starts, 1)

    const later = NOW + 100_000
    writeLock(base, { pid: process.pid, startedAt: new Date(later).toISOString(), beatAt: new Date(later).toISOString() })
    ensurePoller(later, base, start)
    assert.equal(starts, 1)

    ensurePoller(later + 100_000, base, start)
    assert.equal(starts, 2)
  }))

test("ensurePoller waits 30 s between starts", () =>
  withBase((base) => {
    let starts = 0
    const start = () => void (starts += 1)
    const first = NOW + 1_000_000
    ensurePoller(first, base, start)
    ensurePoller(first + 29_999, base, start)
    assert.equal(starts, 1)
    ensurePoller(first + 30_000, base, start)
    assert.equal(starts, 2)
  }))

test("startPoller logs only the first failed start", async () => {
  const logged = mock.method(console, "error", () => {})
  try {
    startPoller("prs-does-not-exist-xyz")
    startPoller("prs-does-not-exist-xyz")
    await new Promise((resolve) => setTimeout(resolve, 100))
    const reports = logged.mock.calls.filter((call) => String(call.arguments[0]).includes("could not be started"))
    assert.equal(reports.length, 1)
  } finally {
    logged.mock.restore()
  }
})

test("startPoller survives a missing command", async () => {
  assert.doesNotThrow(() => startPoller("prs-does-not-exist-xyz"))
  await new Promise((resolve) => setTimeout(resolve, 50))
})
