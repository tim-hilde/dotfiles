// Run: node --test lib/session-mentions.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { collectMentions, findMentionsInHistory, mergeMentions } from "./session-mentions.js";

const user = (text) => ({ type: "user", text });
const synthetic = (source, text) => ({ type: "synthetic", metadata: { source }, text });
const assistant = (...content) => ({ type: "assistant", content });
const text = (value) => ({ type: "text", text: value });
const tool = () => ({ type: "tool", state: { input: { command: "ls" }, content: [{ type: "text", text: "t" }] } });
const itself = (value) => [value];

test("collects text mentions from user and assistant text only", () => {
  const messages = [
    user("a"),
    synthetic("subagent", "b"),
    synthetic("other", "c"),
    assistant(text("d"), { type: "reasoning", text: "e" }, tool()),
    { type: "assistant" },
  ];
  assert.deepEqual(collectMentions(messages, { text: itself }), ["a", "d"]);
});

test("passes subagent results to the subagent finder", () => {
  const messages = [synthetic("subagent", "b"), synthetic("other", "c")];
  assert.deepEqual(collectMentions(messages, { text: itself, subagent: itself }), ["b"]);
});

test("passes tool parts to the tool finder", () => {
  assert.deepEqual(collectMentions([assistant(tool())], { text: itself, tool: () => ["t"] }), ["t"]);
});

test("merge keeps the last mention and the newest items up to the limit", () => {
  assert.deepEqual(mergeMentions(["a", "b", "a", "c"], 2), ["a", "c"]);
  assert.deepEqual(mergeMentions(["a", "b", "a"], Infinity), ["b", "a"]);
});

test("history search without a limit reads every page", async () => {
  const pages = [[user("c")], [user("b")], [user("a")]];
  const requests = [];
  const listPage = async (cursor) => {
    requests.push(cursor);
    const index = cursor ? Number(cursor) : 0;
    return { data: pages[index], cursor: { next: index + 1 < pages.length ? String(index + 1) : undefined } };
  };
  const collect = (messages) => collectMentions(messages, { text: itself });
  assert.deepEqual(await findMentionsInHistory(listPage, collect, Infinity), ["a", "b", "c"]);
  assert.equal(requests.length, 3);
});
