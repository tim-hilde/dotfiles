// Run: node --test test/tmux-tui.test.js
//
// TMUX points at a socket that does not exist, so the plugin's tmux calls fail
// fast and never touch a real tmux server.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync, chmodSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const stateDir = mkdtempSync(join(tmpdir(), "oc-tmux-tui-"));
process.env.OC_TMUX_STATE_DIR = stateDir;
process.env.TMUX = join(stateDir, "no-such-socket") + ",1,0";
process.env.TMUX_PANE = "%990001";
const defaultNotifier = join(stateDir, "default-notifier");
writeFileSync(defaultNotifier, "#!/bin/sh\nexit 0\n");
chmodSync(defaultNotifier, 0o755);
process.env.OC_NOTIFIER_BIN = defaultNotifier;

const { default: plugin } = await import("../plugins/tmux/tui.js");

function makeCtx(env = {}) {
  const handlers = {};
  const toasts = [];
  const ctx = {
    location: undefined,
    ui: {
      router: { current: () => ({ type: "session", sessionID: "a" }) },
      tabs: { enabled: () => false, list: () => [] },
      toast: { show: (toast) => toasts.push(toast) },
    },
    data: {
      location: { default: () => ({ directory: "/Users/tim/dotfiles" }) },
      on: (type, handler) => {
        (handlers[type] ??= new Set()).add(handler);
        return () => handlers[type].delete(handler);
      },
      job: { list: () => [], sync: async () => {}, invalidate: () => {} },
      session: {
        get: (id) =>
          id === "a"
            ? { id, title: env.title ?? "Fix login", location: { directory: "/Users/tim/dotfiles" } }
            : undefined,
        root: (id) => id,
        family: () => ["a"],
        status: () => env.status ?? "running",
        permission: { list: () => [] },
        form: { list: () => [] },
      },
    },
  };
  const fire = (type, event) => handlers[type]?.forEach((handler) => handler(event));
  return { ctx, toasts, fire };
}

const { ctx } = makeCtx();

function installFakes(t, { clients = "attached,UTF-8\\tmain", notifier = "" } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "oc-tmux-fakes-"));
  const notifierLog = join(dir, "notifier.log");
  writeFileSync(
    join(dir, "tmux"),
    `#!/bin/sh\ncase "$1" in\nlist-clients) printf '${clients}\\n';;\ndisplay-message) printf 'main\\t1\\t1\\n';;\nesac\n`,
  );
  writeFileSync(join(dir, "notifier"), `#!/bin/sh\nlog="${notifierLog}"\necho "$@" >> "$log"\n${notifier}\n`);
  chmodSync(join(dir, "tmux"), 0o755);
  chmodSync(join(dir, "notifier"), 0o755);
  const originalPath = process.env.PATH;
  const originalBin = process.env.OC_NOTIFIER_BIN;
  process.env.PATH = `${dir}:${originalPath}`;
  process.env.OC_NOTIFIER_BIN = join(dir, "notifier");
  t.after(() => {
    process.env.PATH = originalPath;
    process.env.OC_NOTIFIER_BIN = originalBin;
  });
  const lines = () => (existsSync(notifierLog) ? readFileSync(notifierLog, "utf8").split("\n").filter(Boolean) : []);
  return { lines, text: () => lines().join("\n") };
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitFor(predicate, ms = 3000) {
  const deadline = Date.now() + ms;
  while (!predicate()) {
    if (Date.now() > deadline) assert.fail("condition not met in time");
    await sleep(20);
  }
}

const stateFile = () => readFileSync(join(stateDir, "990001.json"), "utf8");
const advance = (t, ms) => {
  for (let elapsed = 0; elapsed < ms; elapsed += 1000) t.mock.timers.tick(1000);
};
const mockTime = (t) => t.mock.timers.enable({ apis: ["setInterval", "Date"], now: 1_000_000 });

test("publishes the pane state file and removes it on cleanup", async () => {
  const cleanup = await plugin.setup(ctx);
  const file = join(stateDir, "990001.json");

  const raw = readFileSync(file, "utf8");
  const payload = JSON.parse(raw);
  assert.deepEqual(
    { pane: payload.pane, state: payload.state, title: payload.title, project: payload.project, pid: payload.pid },
    { pane: "%990001", state: "working", title: "Fix login", project: "dotfiles", pid: process.pid },
  );
  assert.deepEqual(Object.keys(payload).sort(), [
    "pane",
    "pid",
    "project",
    "state",
    "title",
    "updatedAt",
  ]);
  // tmux/agent-switch.sh and agent-grid.sh match this with a whitespace-free regex.
  assert.match(raw, /"updatedAt":[0-9]+/);

  await cleanup();
  assert.equal(existsSync(file), false);
});

test("keeps the window title after cleanup by leaving automatic-rename off", async () => {
  const binDir = mkdtempSync(join(tmpdir(), "oc-tmux-bin-"));
  const log = join(binDir, "calls.log");
  writeFileSync(join(binDir, "tmux"), `#!/bin/sh\necho "$@" >> "${log}"\n`);
  chmodSync(join(binDir, "tmux"), 0o755);
  const originalPath = process.env.PATH;
  process.env.PATH = `${binDir}:${originalPath}`;

  try {
    const cleanup = await plugin.setup(ctx);
    await new Promise((resolve) => setTimeout(resolve, 300));
    await cleanup();
    await new Promise((resolve) => setTimeout(resolve, 300));
  } finally {
    process.env.PATH = originalPath;
  }

  const calls = readFileSync(log, "utf8");
  assert.match(calls, /rename-window -t %990001 Fix login/);
  assert.doesNotMatch(calls, /automatic-rename/);
});

test("posts Fertig. once the pane stayed done for five seconds", async (t) => {
  const fake = installFakes(t);
  const env = { status: "running" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  try {
    env.status = "idle";
    advance(t, 4000);
    assert.match(stateFile(), /"state":"working"/);
    await sleep(300);
    assert.deepEqual(fake.lines(), []);

    advance(t, 2000);
    assert.match(stateFile(), /"state":"done"/);
    await waitFor(() => fake.lines().length === 1);
    const line = fake.text();
    for (const part of [
      "-group opencode-tmux-%990001",
      "-title Fix login",
      "-subtitle dotfiles",
      "-message Fertig.",
      "--jump '%990001'",
    ])
      assert.ok(line.includes(part), `${part} missing in ${line}`);
  } finally {
    await cleanup();
  }
});

test("a failed run says Mit Fehler beendet.", async (t) => {
  const fake = installFakes(t);
  const env = { status: "running" };
  mockTime(t);
  const { ctx: failingCtx, fire } = makeCtx(env);
  const cleanup = await plugin.setup(failingCtx);
  try {
    fire("session.execution.failed", { data: { sessionID: "a" } });
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => fake.lines().length === 1);
    assert.ok(fake.text().includes("-message Mit Fehler beendet."));
  } finally {
    await cleanup();
  }
});

test("does not post while Tim looks at the pane", async (t) => {
  const fake = installFakes(t, { clients: "attached,focused,UTF-8\\tmain" });
  const env = { status: "running" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  try {
    env.status = "idle";
    advance(t, 6000);
    assert.match(stateFile(), /"state":"done"/);
    await sleep(300);
    assert.deepEqual(fake.lines(), []);
  } finally {
    await cleanup();
  }
});

test("removes the notification when the agent works again and on cleanup", async (t) => {
  const fake = installFakes(t);
  const env = { status: "running" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  const count = (needle) => fake.lines().filter((line) => line.includes(needle)).length;
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => count("-message Fertig.") === 1);

    env.status = "running";
    advance(t, 1000);
    await waitFor(() => count("-remove opencode-tmux-%990001") === 1);

    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => count("-message Fertig.") === 2);
  } finally {
    await cleanup();
  }
  await waitFor(() => count("-remove opencode-tmux-%990001") === 2);
});

test("a hanging notifier does not stop the state file", async (t) => {
  const fake = installFakes(t, { notifier: "exec sleep 3" });
  const env = { status: "running" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => fake.lines().length === 1);
    assert.match(stateFile(), /"state":"done"/);

    env.status = "running";
    advance(t, 1000);
    assert.match(stateFile(), /"state":"working"/);
  } finally {
    await cleanup();
  }
});

test("a refused notification shows one toast", async (t) => {
  const fake = installFakes(t, { notifier: "exit 3" });
  const env = { status: "running" };
  mockTime(t);
  const { ctx: refusedCtx, toasts } = makeCtx(env);
  const cleanup = await plugin.setup(refusedCtx);
  const posts = () => fake.lines().filter((line) => line.includes("-message Fertig.")).length;
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => toasts.length === 1);

    env.status = "running";
    advance(t, 1000);
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => posts() === 2);
    await sleep(300);
    assert.equal(toasts.length, 1);
    assert.deepEqual(toasts[0], {
      variant: "error",
      title: "Mac-Benachrichtigung",
      message: "macOS erlaubt „OpenCode“ keine Mitteilungen (Systemeinstellungen → Mitteilungen).",
    });
  } finally {
    await cleanup();
  }
});

test("a notifier that is killed shows the timeout toast", async (t) => {
  const fake = installFakes(t, { notifier: "kill -9 $$" });
  const env = { status: "running" };
  mockTime(t);
  const { ctx: killedCtx, toasts } = makeCtx(env);
  const cleanup = await plugin.setup(killedCtx);
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => toasts.length === 1);
    assert.equal(fake.lines().length, 1);
    assert.equal(toasts[0].message, "Benachrichtigung fehlgeschlagen (Code Zeitüberschreitung)");
  } finally {
    await cleanup();
  }
});

test("a missing notifier shows the spawn error code in one toast", async (t) => {
  installFakes(t);
  process.env.OC_NOTIFIER_BIN = join(stateDir, "no-such-notifier");
  const env = { status: "running" };
  mockTime(t);
  const { ctx: missingCtx, toasts } = makeCtx(env);
  const cleanup = await plugin.setup(missingCtx);
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => toasts.length === 1);
    await sleep(300);
    assert.equal(toasts.length, 1);
    assert.equal(toasts[0].message, "Benachrichtigung fehlgeschlagen (Code ENOENT)");
  } finally {
    await cleanup();
  }
});

test("a remove that arrives during a slow post also clears the banner that lands afterwards", async (t) => {
  const fake = installFakes(t, { notifier: '[ "$1" = "-remove" ] || { sleep 1; echo posted >> "$log"; }' });
  const env = { status: "running" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  const removeLine = "-remove opencode-tmux-%990001";
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => fake.lines().some((line) => line.includes("-message Fertig.")));

    env.status = "running";
    advance(t, 1000);
    await waitFor(() => fake.lines().includes("posted"));
    await waitFor(() => {
      const lines = fake.lines();
      return lines.findLastIndex((line) => line === removeLine) > lines.indexOf("posted");
    });
  } finally {
    await cleanup();
  }
});

test("a title starting with a bracket is escaped", async (t) => {
  const fake = installFakes(t);
  const env = { status: "running", title: "[insights] analysis" };
  mockTime(t);
  const cleanup = await plugin.setup(makeCtx(env).ctx);
  try {
    env.status = "idle";
    advance(t, 6000);
    await waitFor(() => fake.lines().length === 1);
    assert.ok(fake.text().includes("-title \\[insights] analysis"), fake.text());
  } finally {
    await cleanup();
  }
});
