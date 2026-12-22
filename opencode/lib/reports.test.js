// Run: node --test lib/reports.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { collectReportPaths, listReports, reportPaths } from "./reports.js";

const env = { home: "/Users/x", tmpdir: "/var/folders/ab/T/" };
// os.tmpdir() lies under /var, a symlink to /private/var; listReports returns real paths.
const tempDir = () => realpathSync(mkdtempSync(join(tmpdir(), "reports-")));
const pathsOf = (reports) => reports.map((report) => report.path);

test("finds paths in prose, backticks and links", () => {
  assert.deepEqual(reportPaths("Seite: /Users/x/a.html.", env), ["/Users/x/a.html"]);
  assert.deepEqual(reportPaths("`/Users/x/b.htm`", env), ["/Users/x/b.htm"]);
  assert.deepEqual(reportPaths("[Bericht](/Users/x/c.html)", env), ["/Users/x/c.html"]);
  assert.deepEqual(reportPaths("file:///Users/x/d.html", env), ["/Users/x/d.html"]);
});

test("expands home and TMPDIR", () => {
  assert.deepEqual(reportPaths("~/r/e.html und $TMPDIR/opencode/f.html", env), [
    "/Users/x/r/e.html",
    "/var/folders/ab/T/opencode/f.html",
  ]);
});

test("ignores web URLs and relative paths", () => {
  const text =
    "https://docs.pytest.org/en/stable/how-to/capture-warnings.html docs/x/index.html review.html /Users/x/a.html.bak";
  assert.deepEqual(reportPaths(text, env), []);
});

test("collects report paths from user and assistant text, not from subagent results or tools", () => {
  const messages = [
    { type: "user", text: "Schau /Users/x/a.html" },
    { type: "synthetic", metadata: { source: "subagent" }, text: "Fertig: /Users/x/b.html" },
    {
      type: "assistant",
      content: [
        { type: "tool", state: { input: { path: "/Users/x/c.html" }, content: [{ type: "text", text: "/Users/x/c.html" }] } },
        { type: "text", text: "Bericht: /Users/x/d.html" },
      ],
    },
  ];
  assert.deepEqual(collectReportPaths(messages), ["/Users/x/a.html", "/Users/x/d.html"]);
});

test("lists existing files with their title or file name", async () => {
  const dir = tempDir();
  writeFileSync(join(dir, "t.html"), "<html><head><title>\n  Bericht  A\n</title></head></html>");
  writeFileSync(join(dir, "n.html"), "<p>ohne Titel</p>");
  mkdirSync(join(dir, "d.html"));
  const paths = ["t.html", "missing.html", "d.html", "n.html"].map((name) => join(dir, name));
  assert.deepEqual(await listReports(paths), [
    { path: join(dir, "t.html"), title: "Bericht A" },
    { path: join(dir, "n.html"), title: "n.html" },
  ]);
});

test("lists a file named through a symlink once", async () => {
  const dir = tempDir();
  const real = join(dir, "real");
  mkdirSync(real);
  writeFileSync(join(real, "a.html"), "a");
  writeFileSync(join(real, "b.html"), "b");
  symlinkSync(real, join(dir, "link"));
  const list = await listReports([join(dir, "link", "a.html"), join(real, "b.html"), join(real, "a.html")]);
  assert.deepEqual(pathsOf(list), [join(real, "b.html"), join(real, "a.html")]);
});

test("the limit counts existing files only", async () => {
  const dir = tempDir();
  const paths = Array.from({ length: 11 }, (_, index) => join(dir, `${index}.html`));
  for (const path of paths) writeFileSync(path, "x");
  const list = await listReports([...paths, join(dir, "gone.html")], 10);
  assert.deepEqual(pathsOf(list), paths.slice(1));
});
test("shows the file name for reports that share a title", async () => {
  const dir = tempDir();
  writeFileSync(join(dir, "a.html"), "<title>Bericht</title>");
  writeFileSync(join(dir, "b.html"), "<title>Bericht</title>");
  writeFileSync(join(dir, "c.html"), "<title>Anders</title>");
  const list = await listReports(["a.html", "b.html", "c.html"].map((name) => join(dir, name)));
  assert.deepEqual(list.map((report) => report.title), ["a.html", "b.html", "Anders"]);
});

test("logs an unexpected read error and lists the other reports", async (t) => {
  const dir = tempDir();
  writeFileSync(join(dir, "ok.html"), "<title>Gut</title>");
  writeFileSync(join(dir, "locked.html"), "<title>Gesperrt</title>");
  chmodSync(join(dir, "locked.html"), 0o000);
  const logged = t.mock.method(console, "error", () => {});
  const list = await listReports([join(dir, "locked.html"), join(dir, "ok.html")]);
  assert.deepEqual(pathsOf(list), [join(dir, "ok.html")]);
  assert.equal(logged.mock.callCount(), 1);
  assert.equal(logged.mock.calls[0].arguments[0].code, "EACCES");
});

test("does not log a missing file", async (t) => {
  const logged = t.mock.method(console, "error", () => {});
  assert.deepEqual(await listReports([join(tempDir(), "gone.html")]), []);
  assert.equal(logged.mock.callCount(), 0);
});