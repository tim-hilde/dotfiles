// Run: node --test lib/pane-notify.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  DONE_SETTLE_MS,
  clickCommand,
  isLookingAt,
  notifyAction,
  requestMessage,
  settleState,
} from "./pane-notify.js";

const view = (state, root = "ses_a") => ({ state, root });

test("settleState holds done for DONE_SETTLE_MS after working", () => {
  const last = { state: "working", root: "ses_a" };
  const first = settleState({ last, view: view("done"), doneSince: undefined, now: 10_000 });
  assert.deepEqual(first, { state: "working", doneSince: 10_000 });
  const almost = settleState({ last, view: view("done"), doneSince: 10_000, now: 10_000 + DONE_SETTLE_MS - 1 });
  assert.deepEqual(almost, { state: "working", doneSince: 10_000 });
  const settled = settleState({ last, view: view("done"), doneSince: 10_000, now: 10_000 + DONE_SETTLE_MS });
  assert.deepEqual(settled, { state: "done", doneSince: undefined });
});

test("settleState restarts the wait after a working view in between", () => {
  const last = { state: "working", root: "ses_a" };
  const working = settleState({ last, view: view("working"), doneSince: 10_000, now: 12_000 });
  assert.deepEqual(working, { state: "working", doneSince: undefined });
  const again = settleState({ last, view: view("done"), doneSince: working.doneSince, now: 14_000 });
  assert.deepEqual(again, { state: "working", doneSince: 14_000 });
});

test("settleState applies waiting at once", () => {
  const last = { state: "working", root: "ses_a" };
  assert.deepEqual(settleState({ last, view: view("waiting"), doneSince: 10_000, now: 11_000 }), {
    state: "waiting",
    doneSince: undefined,
  });
});

test("settleState reports done at once after waiting, after a root change and on the first tick", () => {
  const done = { state: "done", doneSince: undefined };
  assert.deepEqual(
    settleState({ last: { state: "waiting", root: "ses_a" }, view: view("done"), doneSince: undefined, now: 1 }),
    done,
  );
  assert.deepEqual(
    settleState({ last: { state: "working", root: "ses_a" }, view: view("done", "ses_b"), doneSince: undefined, now: 1 }),
    done,
  );
  assert.deepEqual(settleState({ last: undefined, view: view("done"), doneSince: undefined, now: 1 }), done);
});

const snap = (state, request, root = "ses_a") => ({ root, state, request });
const question = { kind: "question", text: "Wer soll senden?" };

test("notifyAction stays quiet on the first tick", () => {
  assert.equal(notifyAction(undefined, snap("done"), { failed: false }), undefined);
});

test("notifyAction posts Fertig. when working turns done", () => {
  assert.deepEqual(notifyAction(snap("working"), snap("done"), { failed: false }), {
    type: "post",
    message: "Fertig.",
  });
});

test("notifyAction posts the failure copy when the session failed", () => {
  assert.deepEqual(notifyAction(snap("working"), snap("done"), { failed: true }), {
    type: "post",
    message: "Mit Fehler beendet.",
  });
});

test("notifyAction removes the banner when work resumes", () => {
  assert.deepEqual(notifyAction(snap("done"), snap("working"), { failed: false }), { type: "remove" });
});

test("notifyAction removes without a post when the pane switches sessions", () => {
  assert.deepEqual(
    notifyAction(snap("waiting", question), snap("waiting", question, "ses_b"), { failed: false }),
    { type: "remove" },
  );
});

test("notifyAction posts a question when the pane starts waiting", () => {
  assert.deepEqual(notifyAction(snap("done"), snap("waiting", question), { failed: false }), {
    type: "post",
    message: "Wartet auf dich: Wer soll senden?",
  });
});

test("notifyAction stays quiet while the same request stays open", () => {
  assert.equal(notifyAction(snap("waiting", question), snap("waiting", { ...question }), { failed: false }), undefined);
});

test("notifyAction posts again for a different request", () => {
  const other = { kind: "question", text: "Welche Datei?" };
  assert.deepEqual(notifyAction(snap("waiting", question), snap("waiting", other), { failed: false }), {
    type: "post",
    message: "Wartet auf dich: Welche Datei?",
  });
});

test("notifyAction posts again when only the request kind differs", () => {
  const permission = { kind: "permission", text: question.text };
  assert.deepEqual(notifyAction(snap("waiting", question), snap("waiting", permission), { failed: false }), {
    type: "post",
    message: "Braucht Freigabe: Wer soll senden?",
  });
});

test("notifyAction removes the request banner when waiting turns done", () => {
  assert.deepEqual(notifyAction(snap("waiting", question), snap("done"), { failed: false }), { type: "remove" });
});

test("requestMessage collapses whitespace into one line", () => {
  assert.equal(
    requestMessage({ kind: "permission", text: "shell git push\n origin" }),
    "Braucht Freigabe: shell git push origin",
  );
});

test("requestMessage cuts long text to 200 characters", () => {
  const message = requestMessage({ kind: "question", text: "x".repeat(500) });
  assert.equal(message.length, 200);
  assert.ok(message.endsWith("…"));
});

test("requestMessage has no dangling colon for an empty question", () => {
  assert.equal(requestMessage({ kind: "question", text: " \n " }), "Wartet auf dich.");
});

test("requestMessage has no dangling colon for an empty permission", () => {
  assert.equal(requestMessage({ kind: "permission", text: "" }), "Braucht Freigabe.");
});

test("isLookingAt is true for the active pane in a focused client's session", () => {
  assert.equal(isLookingAt({ clients: "attached,focused,UTF-8\tmerlin\n", paneInfo: "merlin\t1\t1\n" }), true);
});

test("isLookingAt is false without the focused flag", () => {
  assert.equal(isLookingAt({ clients: "attached,UTF-8\tmerlin\n", paneInfo: "merlin\t1\t1\n" }), false);
});

test("isLookingAt is false when the focused client shows another session", () => {
  assert.equal(isLookingAt({ clients: "attached,focused\tother\n", paneInfo: "merlin\t1\t1\n" }), false);
});

test("isLookingAt is false for an inactive pane or window", () => {
  assert.equal(isLookingAt({ clients: "attached,focused\tmerlin\n", paneInfo: "merlin\t1\t0\n" }), false);
  assert.equal(isLookingAt({ clients: "attached,focused\tmerlin\n", paneInfo: "merlin\t0\t1\n" }), false);
});

test("isLookingAt is false without clients", () => {
  assert.equal(isLookingAt({ clients: "", paneInfo: "merlin\t1\t1\n" }), false);
});

test("clickCommand jumps to the pane and brings Ghostty forward", () => {
  assert.equal(
    clickCommand("%12", "/Users/tim"),
    "PATH=/opt/homebrew/bin:$PATH '/Users/tim/.config/tmux/agent-switch.sh' --jump '%12'; open -b com.mitchellh.ghostty",
  );
});
