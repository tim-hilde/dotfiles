// Run: node --test lib/server-running.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { watchServerJobs, watchServerRunning } from "./server-running.js";

const RUNNING = { type: "running" };

// `running` is what the TUI store holds as running. `answers` are the server's
// replies in order (the last one repeats): a value, or a function that may
// change the store, fire events, throw, or receive the request's options.
function fake({ running = [], answers = [{}] } = {}) {
  const store = new Set(running);
  const handlers = new Map();
  const calls = { requests: 0, offs: 0 };
  const ctx = {
    data: {
      session: {
        active: () => [...store],
        status: (id) => (store.has(id) ? "running" : "idle"),
      },
      on: (type, handler) => {
        handlers.set(type, handler);
        return () => calls.offs++;
      },
    },
    client: {
      session: {
        active: async (options) => {
          calls.requests++;
          const answer = answers.length > 1 ? answers.shift() : answers[0];
          return typeof answer === "function" ? answer(options) : answer;
        },
      },
    },
  };
  const start = (sessionID) =>
    handlers.get("session.execution.started")({ data: { sessionID } });
  return { ctx, store, calls, start };
}

const watch = (f, intervalMs = 1e9) => watchServerRunning(f.ctx, intervalMs);

test("hides a session the server no longer runs", async () => {
  const server = watch(fake({ running: ["a"], answers: [{}] }));
  await server.refresh();
  assert.equal(server.isRunning("a"), false);
  server.dispose();
});

test("keeps a session the server still runs", async () => {
  const server = watch(fake({ running: ["a"], answers: [{ a: RUNNING }] }));
  await server.refresh();
  assert.equal(server.isRunning("a"), true);
  server.dispose();
});

test("idle in the TUI is never running", async () => {
  const server = watch(fake({ answers: [{ a: RUNNING }] }));
  await server.refresh();
  assert.equal(server.isRunning("a"), false);
  server.dispose();
});

test("keeps a run that starts during the request", async () => {
  const f = fake({ running: ["a"] });
  f.ctx.client.session.active = async () => {
    f.store.add("b");
    return { a: RUNNING };
  };
  const server = watch(f);
  await server.refresh();
  assert.equal(server.isRunning("b"), true);
  server.dispose();
});

test("asks nothing while nothing runs", async () => {
  const f = fake();
  const server = watch(f);
  await server.refresh();
  assert.equal(f.calls.requests, 0);
  server.dispose();
});

test("keeps the last answer when a request fails", async () => {
  const f = fake({
    running: ["a"],
    answers: [{}, () => Promise.reject(new Error("service restarting"))],
  });
  const server = watch(f);
  await server.refresh();
  await server.refresh();
  assert.equal(server.isRunning("a"), false);
  server.dispose();
});

test("a falsely stale session heals on the next answer", async () => {
  const server = watch(fake({ running: ["a"], answers: [{}, { a: RUNNING }] }));
  await server.refresh();
  await server.refresh();
  assert.equal(server.isRunning("a"), true);
  server.dispose();
});

test("shows a stale session again when it starts a new run", async () => {
  const f = fake({ running: ["a"], answers: [{}] });
  const server = watch(f);
  await server.refresh();
  f.start("a");
  assert.equal(server.isRunning("a"), true);
  server.dispose();
});

test("a run that restarts during the request stays visible", async () => {
  const f = fake({ running: ["a"] });
  f.ctx.client.session.active = async () => {
    f.start("a");
    return {};
  };
  const server = watch(f);
  await server.refresh();
  assert.equal(server.isRunning("a"), true);
  server.dispose();
});

test("overlapping refreshes send one request", async () => {
  let reply;
  const f = fake({ running: ["a"], answers: [() => new Promise((resolve) => (reply = resolve))] });
  const server = watch(f);
  const first = server.refresh();
  const second = server.refresh();
  reply({});
  await Promise.all([first, second]);
  assert.equal(f.calls.requests, 1);
  assert.equal(server.isRunning("a"), false);
  server.dispose();
});

test("a hanging request is given up so later checks still run", async () => {
  const hang = ({ signal }) =>
    new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason)));
  const f = fake({ running: ["a"], answers: [hang, {}] });
  const server = watch(f, 20);
  // The watcher's timers are unref'd; keep node alive until the abort fires.
  const keepAlive = setTimeout(() => {}, 1000);
  await server.refresh();
  await server.refresh();
  clearTimeout(keepAlive);
  assert.equal(server.isRunning("a"), false);
  server.dispose();
});

test("dispose stops listening for new runs", () => {
  const f = fake();
  watch(f).dispose();
  assert.equal(f.calls.offs, 1);
});

// `answers` are the server's replies in order (the last one repeats): a list of running jobs, or a function that throws.
function fakeJobs(answers = [[]]) {
  const calls = { requests: 0 };
  const ctx = {
    client: {
      experimental: {
        job: {
          list: async () => {
            calls.requests++;
            const answer = answers.length > 1 ? answers.shift() : answers[0];
            return typeof answer === "function" ? answer() : answer;
          },
        },
      },
    },
  };
  return { ctx, calls };
}

const job = (id, started = Date.now() - 60_000) => ({ id, time: { started } });

test("hides a job that started before the server's answer and is missing from it", async () => {
  const jobs = watchServerJobs(fakeJobs([[]]).ctx, 1e9);
  assert.equal(jobs.isLive(job("j1")), true);
  await jobs.refresh();
  assert.equal(jobs.isLive(job("j1")), false);
  jobs.dispose();
});

test("keeps a job the server still runs", async () => {
  const jobs = watchServerJobs(fakeJobs([[{ id: "j1" }]]).ctx, 1e9);
  jobs.isLive(job("j1"));
  await jobs.refresh();
  assert.equal(jobs.isLive(job("j1")), true);
  jobs.dispose();
});

test("keeps a job that started after the request began", async () => {
  const jobs = watchServerJobs(fakeJobs([[]]).ctx, 1e9);
  jobs.isLive(job("j1"));
  await jobs.refresh();
  assert.equal(jobs.isLive(job("j2", Date.now() + 1_000)), true);
  jobs.dispose();
});

test("asks about jobs only after one was checked", async () => {
  const f = fakeJobs([[]]);
  const jobs = watchServerJobs(f.ctx, 1e9);
  await jobs.refresh();
  assert.equal(f.calls.requests, 0);
  jobs.isLive(job("j1"));
  await jobs.refresh();
  assert.equal(f.calls.requests, 1);
  jobs.dispose();
});

test("keeps the last job answer when a request fails", async () => {
  const jobs = watchServerJobs(fakeJobs([[], () => { throw new Error("down"); }]).ctx, 1e9);
  jobs.isLive(job("j1"));
  await jobs.refresh();
  jobs.isLive(job("j1"));
  await jobs.refresh();
  assert.equal(jobs.isLive(job("j1")), false);
  jobs.dispose();
});