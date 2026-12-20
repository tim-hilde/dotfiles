// Run: node --test lib/tmux-pane-view.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { derivePaneView, paneRoots } from "./tmux-pane-view.js";

// Mirrors the slice of the V2 TUI plugin context the view reads. `sessions`
// maps id → { parentID?, title?, location?, running?, permissions?, forms? };
// `jobs` lists the running background jobs { kind, sessionID, persistent? }.
// `isRunning`, when given, replaces the view's own running check.
const DEFAULT_DIRECTORY = "/Users/tim/dotfiles";

function context({ route = { type: "home" }, sessions = {}, tabs, familyIndex = true, jobs = [] } = {}) {
  const rootOf = (id) => {
    let current = id;
    while (sessions[current]?.parentID) current = sessions[current].parentID;
    return current;
  };
  return {
    location: undefined,
    ui: {
      router: { current: () => route },
      tabs: {
        enabled: () => tabs !== undefined,
        list: () => (tabs ?? []).map((sessionID) => ({ sessionID })),
      },
    },
    data: {
      location: { default: () => ({ directory: DEFAULT_DIRECTORY }) },
      job: {
        list: (root) =>
          jobs
            .filter((job) => rootOf(job.sessionID) === root)
            .map((job, index) => ({ id: `job_${index}`, status: "running", ...job })),
      },
      session: {
        get: (id) => (sessions[id] ? { id, ...sessions[id] } : undefined),
        root: rootOf,
        family: (root) =>
          familyIndex ? Object.keys(sessions).filter((id) => rootOf(id) === root) : [],
        status: (id) => (sessions[id]?.running ? "running" : "idle"),
        permission: { list: (id) => sessions[id]?.permissions },
        form: { list: (id) => sessions[id]?.forms },
      },
    },
  };
}

const view = ({ isRunning, ...state } = {}) => derivePaneView(context(state), isRunning);

const at = (sessionID) => ({ type: "session", sessionID });

test("home screen without tabs is done, untitled, in the TUI's directory", () => {
  assert.deepEqual(view(), {
    state: "done",
    title: "",
    project: "dotfiles",
    root: undefined,
    request: undefined,
  });
});

test("idle shown session is done and titled", () => {
  const result = view({ route: at("a"), sessions: { a: { title: "Fix login" } } });
  assert.equal(result.state, "done");
  assert.equal(result.title, "Fix login");
});

test("a subagent view shows the root session's title", () => {
  const sessions = { a: { title: "Fix login" }, b: { parentID: "a", title: "explore" } };
  assert.equal(view({ route: at("b"), sessions }).title, "Fix login");
});

test("a subagent view reports the root session id", () => {
  const sessions = { a: {}, b: { parentID: "a" } };
  assert.equal(view({ route: at("b"), sessions }).root, "a");
});

test("a pending permission in a subagent is the request", () => {
  const sessions = {
    a: {},
    b: {
      parentID: "a",
      permissions: [{ id: "per_1", action: "shell", resources: ["git push origin main", "x"] }],
    },
  };
  assert.deepEqual(view({ route: at("a"), sessions }).request, {
    kind: "permission",
    text: "shell git push origin main",
  });
});

test("a permission without resources is the action alone", () => {
  const sessions = { a: { permissions: [{ id: "per_1", action: "edit", resources: [] }] } };
  assert.equal(view({ route: at("a"), sessions }).request.text, "edit");
});

test("a pending question uses the field description, then title, then form title", () => {
  const questionOf = (form) =>
    view({ route: at("a"), sessions: { a: { forms: [{ id: "frm_1", ...form }] } } }).request;
  assert.deepEqual(
    questionOf({
      title: "Questions",
      fields: [{ key: "q", title: "Versand", description: "Wer soll senden?" }],
    }),
    { kind: "question", text: "Wer soll senden?" },
  );
  assert.equal(
    questionOf({ title: "Questions", fields: [{ key: "q", title: "Versand" }] }).text,
    "Versand",
  );
  assert.equal(questionOf({ title: "Questions", fields: [{ key: "q" }] }).text, "Questions");
});

test("a member's permission comes before its form", () => {
  const sessions = {
    a: {
      permissions: [{ id: "per_1", action: "edit", resources: ["x.js"] }],
      forms: [{ id: "frm_1", title: "Questions", fields: [{ key: "q" }] }],
    },
  };
  assert.equal(view({ route: at("a"), sessions }).request.kind, "permission");
});

test("a running subagent makes the shown session working", () => {
  const sessions = { a: { title: "Fix login" }, b: { parentID: "a", running: true } };
  assert.equal(view({ route: at("a"), sessions }).state, "working");
});

test("a pending permission in the family wins over running", () => {
  const sessions = {
    a: { running: true },
    b: { parentID: "a", running: true, permissions: [{ id: "per_1", action: "edit", resources: [] }] },
  };
  assert.equal(view({ route: at("a"), sessions }).state, "waiting");
});

test("a pending form (question) is waiting", () => {
  const sessions = { a: { running: true, forms: [{ id: "frm_1", title: "Questions", fields: [{ key: "q" }] }] } };
  assert.equal(view({ route: at("a"), sessions }).state, "waiting");
});

test("resolved permissions and forms leave no waiting state behind", () => {
  const sessions = { a: { permissions: [], forms: [] } };
  assert.equal(view({ route: at("a"), sessions }).state, "done");
});

test("a running background tab makes the pane working", () => {
  const sessions = { a: { title: "Shown" }, c: { title: "Background", running: true } };
  const result = view({ route: at("a"), sessions, tabs: ["a", "c"] });
  assert.equal(result.state, "working");
  assert.equal(result.title, "Shown");
});

test("project comes from the shown session's directory", () => {
  const sessions = { a: { location: { directory: "/Users/tim/code/ris-mvp" } } };
  assert.equal(view({ route: at("a"), sessions }).project, "ris-mvp");
});

test("without a family index the root session itself still counts", () => {
  const sessions = { a: { running: true } };
  assert.equal(view({ route: at("a"), sessions, familyIndex: false }).state, "working");
});

test("a background Code Mode script keeps an idle session working", () => {
  const jobs = [{ kind: "codemode", sessionID: "a" }];
  assert.equal(view({ route: at("a"), sessions: { a: {} }, jobs }).state, "working");
});

test("a background shell keeps an idle session working", () => {
  const jobs = [{ kind: "shell", sessionID: "a" }];
  assert.equal(view({ route: at("a"), sessions: { a: {} }, jobs }).state, "working");
});

test("a subagent's background script keeps the family working", () => {
  const sessions = { a: {}, b: { parentID: "a" } };
  const jobs = [{ kind: "codemode", sessionID: "b" }];
  assert.equal(view({ route: at("a"), sessions, jobs }).state, "working");
});

test("a persistent shell such as a dev server does not count", () => {
  const jobs = [{ kind: "shell", sessionID: "a", persistent: true }];
  assert.equal(view({ route: at("a"), sessions: { a: {} }, jobs }).state, "done");
});

test("image and video jobs do not count", () => {
  const jobs = [{ kind: "image", sessionID: "a" }, { kind: "video", sessionID: "a" }];
  assert.equal(view({ route: at("a"), sessions: { a: {} }, jobs }).state, "done");
});

test("another session's background script does not count", () => {
  const jobs = [{ kind: "codemode", sessionID: "x" }];
  assert.equal(view({ route: at("a"), sessions: { a: {}, x: {} }, jobs }).state, "done");
});

test("a pending permission wins over a background script", () => {
  const sessions = { a: { permissions: [{ id: "per_1", action: "edit", resources: [] }] } };
  const jobs = [{ kind: "codemode", sessionID: "a" }];
  assert.equal(view({ route: at("a"), sessions, jobs }).state, "waiting");
});

test("a tab's background script makes the pane working", () => {
  const sessions = { a: {}, c: {} };
  const jobs = [{ kind: "codemode", sessionID: "c" }];
  assert.equal(view({ route: at("a"), sessions, tabs: ["a", "c"], jobs }).state, "working");
});

test("pane roots are the shown session's root and each tab's root, once", () => {
  const sessions = { a: {}, b: { parentID: "a" }, c: {} };
  assert.deepEqual(paneRoots(context({ route: at("b"), sessions, tabs: ["a", "b", "c"] })), ["a", "c"]);
  assert.deepEqual(paneRoots(context()), []);
});

test("a member the server no longer runs is done", () => {
  const sessions = { a: { title: "Fix login" }, b: { parentID: "a", running: true } };
  const result = view({
    route: at("a"),
    sessions,
    isRunning: (id) => id !== "b" && sessions[id]?.running === true,
  });
  assert.equal(result.state, "done");
});
